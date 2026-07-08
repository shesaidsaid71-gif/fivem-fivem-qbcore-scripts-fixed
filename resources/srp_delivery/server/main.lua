--[[
    srp_delivery - server/main.lua
    SERVER-AUTHORITATIVE core of the delivery job.

    Responsibilities:
      - Build and own each player's route state (the client is never trusted with it).
      - Validate every delivery: active route, correct stop index, distance, cooldown.
      - Decide ALL money and XP. The client only sends "I finished stop N"; the server
        re-checks everything and pays the amount IT calculates from the stored level.
      - Persist XP/level to the database.

    SECURITY MODEL (why each guard exists is commented inline):
      Money is added with Player.Functions.AddMoney only here, never client-side.
      Amounts are derived from server config + stored level, never from the net payload.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- ====================================================================================
-- In-memory state
-- ====================================================================================

-- activeRoutes[src] = { stops = { vector4, ... }, current = 1, started = os.time() }
-- "current" is the ONLY stop index the server will accept next (no skipping/replaying).
local activeRoutes = {}

-- lastDelivery[src] = os.time() of the last accepted delivery (per-source cooldown).
local lastDelivery = {}

-- xpCache[citizenid] = { xp = INT, level = INT }
-- Loaded lazily from DB on first use, then kept in sync on every change.
local xpCache = {}

-- ====================================================================================
-- XP / level persistence
-- ====================================================================================

-- Load (or lazily create) a player's XP row. Always returns a table with xp + level.
local function loadXp(citizenid)
    if xpCache[citizenid] then
        return xpCache[citizenid]
    end

    local row = MySQL.single.await(
        'SELECT xp, level FROM player_delivery_xp WHERE citizenid = ?',
        { citizenid }
    )

    if row then
        xpCache[citizenid] = { xp = row.xp, level = row.level }
    else
        -- First time this player works the job: seed a level-1 row.
        xpCache[citizenid] = { xp = 0, level = 1 }
        MySQL.insert.await(
            'INSERT INTO player_delivery_xp (citizenid, xp, level) VALUES (?, ?, ?)',
            { citizenid, 0, 1 }
        )
    end

    return xpCache[citizenid]
end

-- Persist the current cached xp/level for a player.
local function saveXp(citizenid)
    local data = xpCache[citizenid]
    if not data then return end
    MySQL.update.await(
        'UPDATE player_delivery_xp SET xp = ?, level = ? WHERE citizenid = ?',
        { data.xp, data.level, citizenid }
    )
end

-- Award XP and handle (possibly multiple) level-ups. Returns the new level.
-- Threshold to reach the next level is (currentLevel * Config.XpPerLevel).
local function awardXp(citizenid, amount)
    local data = loadXp(citizenid)
    data.xp = data.xp + amount

    -- Loop in case a single award crosses more than one threshold.
    while data.level < Config.MaxLevel and data.xp >= (data.level * Config.XpPerLevel) do
        data.xp = data.xp - (data.level * Config.XpPerLevel)
        data.level = data.level + 1
    end

    -- At max level we stop accumulating overflow XP so the bar stays clean.
    if data.level >= Config.MaxLevel then
        data.level = Config.MaxLevel
        data.xp = 0
    end

    saveXp(citizenid)
    return data.level
end

-- ====================================================================================
-- Payout calculation (server-only)
-- ====================================================================================

-- payout = floor(BasePay * (1 + (level-1) * PayPerLevel)), clamped to MaxPay.
-- The level used here comes from the DB-backed cache, NOT from anything the client sent.
local function calcPayout(level)
    local pay = math.floor(Config.BasePay * (1 + (level - 1) * Config.PayPerLevel))
    if pay > Config.MaxPay then
        pay = Config.MaxPay
    end
    if pay < 0 then
        pay = 0
    end
    return pay
end

-- ====================================================================================
-- Helpers
-- ====================================================================================

-- Fisher-Yates shuffle on a COPY of the source list, then take the first n entries.
-- Used to build a randomised route subset from Config.Locations.
local function buildRoute(n)
    local pool = {}
    for i = 1, #Config.Locations do
        pool[i] = Config.Locations[i]
    end

    for i = #pool, 2, -1 do
        local j = math.random(i)
        pool[i], pool[j] = pool[j], pool[i]
    end

    local route = {}
    for i = 1, math.min(n, #pool) do
        route[i] = pool[i]
    end
    return route
end

-- Strip the route down to the plain data the client needs to draw blips/markers.
-- We deliberately send coords only; the client cannot infer payouts from this.
local function routeForClient(route)
    local out = {}
    for i = 1, #route do
        local v = route[i]
        out[i] = { x = v.x, y = v.y, z = v.z, w = v.w }
    end
    return out
end

-- Server-side distance check between a player's ped and a target stop.
local function isNearStop(src, stop)
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    local pcoords = GetEntityCoords(ped)
    local target = vector3(stop.x, stop.y, stop.z)
    return #(pcoords - target) < Config.StopRadius
end

-- ====================================================================================
-- Callback: start a shift  ->  returns the route (coords only) or false
-- ====================================================================================

lib.callback.register('srp_delivery:start', function(source)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return false end -- never trust an unknown/disconnected source

    -- Distance gate: the player must actually be at the job ped to start a shift.
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    local pcoords = GetEntityCoords(ped)
    local pedCoords = vector3(Config.Ped.coords.x, Config.Ped.coords.y, Config.Ped.coords.z)
    if #(pcoords - pedCoords) > 5.0 then
        return false
    end

    -- Make sure XP is loaded so level/payout are ready when deliveries come in.
    local data = loadXp(Player.PlayerData.citizenid)

    local route = buildRoute(Config.StopsPerRoute)
    activeRoutes[src] = {
        stops = route,
        current = 1,
        started = os.time()
    }
    lastDelivery[src] = 0 -- reset cooldown for the new shift

    return {
        stops = routeForClient(route),
        level = data.level,
        xp = data.xp,
        xpPerLevel = Config.XpPerLevel
    }
end)

-- ====================================================================================
-- Callback: deliver a package at stop `index`
-- ====================================================================================

lib.callback.register('srp_delivery:deliver', function(source, index)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return false end

    local route = activeRoutes[src]
    -- Guard 1: ignore events from players with no active route.
    if not route then
        return false
    end

    -- Guard 2: sanitize the index. It must be a positive integer within range.
    if type(index) ~= 'number' or index ~= math.floor(index) or index < 1 or index > #route.stops then
        print(('[srp_delivery] %s sent an out-of-range stop index (%s)'):format(src, tostring(index)))
        return false
    end

    -- Guard 3: no skipping/replaying. The submitted index MUST be the current expected stop.
    if index ~= route.current then
        print(('[srp_delivery] %s tried to deliver stop %d but expected %d (skip attempt)'):format(src, index, route.current))
        return false
    end

    -- Guard 4: per-source cooldown to block delivery spam.
    local now = os.time()
    if (now - (lastDelivery[src] or 0)) < Config.MinSecondsBetweenStops then
        print(('[srp_delivery] %s delivered too fast (cooldown)'):format(src))
        return false
    end

    -- Guard 5: server-side distance check (blocks teleport / coord spoofing).
    local stop = route.stops[index]
    if not isNearStop(src, stop) then
        print(('[srp_delivery] %s is not near stop %d (distance/teleport block)'):format(src, index))
        return false
    end

    -- ---- All checks passed: the SERVER now decides the rewards. ----
    lastDelivery[src] = now

    local citizenid = Player.PlayerData.citizenid
    local data = loadXp(citizenid)

    -- Payout is computed from the stored level, not from any client value.
    local payout = calcPayout(data.level)
    Player.Functions.AddMoney('cash', payout, 'srp_delivery-stop')

    -- Award XP (may level up). Use the level AFTER the award for feedback.
    local newLevel = awardXp(citizenid, Config.XpPerStop)

    -- Advance to the next stop.
    route.current = route.current + 1
    local finished = route.current > #route.stops

    local bonus = 0
    if finished then
        -- Whole route done: pay the completion bonus to bank and clear state.
        bonus = Config.EndBonus
        Player.Functions.AddMoney('bank', bonus, 'srp_delivery-route-bonus')
        activeRoutes[src] = nil
    end

    return {
        ok = true,
        payout = payout,
        bonus = bonus,
        finished = finished,
        nextStop = finished and 0 or route.current,
        level = newLevel,
        xp = data.xp,
        xpPerLevel = Config.XpPerLevel
    }
end)

-- ====================================================================================
-- Callback: end a shift early
-- ====================================================================================

lib.callback.register('srp_delivery:end', function(source)
    local src = source
    activeRoutes[src] = nil
    return true
end)

-- ====================================================================================
-- Cleanup: drop in-memory state when a player disconnects to avoid leaks/stale data.
-- ====================================================================================

AddEventHandler('playerDropped', function()
    local src = source
    activeRoutes[src] = nil
    lastDelivery[src] = nil
end)
