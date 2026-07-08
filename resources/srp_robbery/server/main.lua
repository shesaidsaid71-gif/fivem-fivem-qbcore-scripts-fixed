-- srp_robbery / server/main.lua
-- Server side: the single source of truth for store robberies.
-- It validates EVERYTHING the client claims (player exists, real distance, cooldowns, cop gate),
-- decides the reward itself, enforces per-store + global cooldowns, fires the dispatch alert,
-- and writes a log row. The client is never trusted with money, amounts, positions or timing.

local QBCore = exports['qb-core']:GetCoreObject()

-- ---------------------------------------------------------------------------
-- State tables (server memory only)
-- ---------------------------------------------------------------------------

-- activeRobberies[storeId] = { citizenid = ..., startedAt = os.time(), paid = false }
-- Tracks which player is currently robbing which store so a different player cannot "complete" it.
local activeRobberies = {}

-- storeCooldownUntil[storeId] = os.time() epoch until which the store cannot be robbed again.
local storeCooldownUntil = {}

-- Global cooldown across all stores. Single timestamp.
local globalCooldownUntil = 0

-- Per-source rate limit to stop event spam. lastAttempt[src] = os.time().
local lastAttempt = {}
local RATE_LIMIT_SECONDS = 3

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Server-side distance check: compares the player's REAL ped position to the store coords.
-- This is the anti-teleport / anti-spoof guard required at both tryStart and complete.
local function isPlayerNearStore(src, store)
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    local pcoords = GetEntityCoords(ped)
    return #(pcoords - store.coords) < Config.RobberyRange
end

-- Counts ON-DUTY police across all online players. The client cannot influence this.
local function countOnDutyCops()
    local count = 0
    local players = QBCore.Functions.GetQBPlayers()
    for _, Player in pairs(players) do
        if Player and Player.PlayerData and Player.PlayerData.job then
            local job = Player.PlayerData.job
            if job.name == 'police' and job.onduty then
                count = count + 1
            end
        end
    end
    return count
end

-- Simple per-source rate limiter. Returns true if the call is allowed (and records the timestamp).
local function passesRateLimit(src)
    local now = os.time()
    if lastAttempt[src] and (now - lastAttempt[src]) < RATE_LIMIT_SECONDS then
        return false
    end
    lastAttempt[src] = now
    return true
end

-- Fires the dispatch alert through srp_dispatch. Wrapped in pcall so a missing/disabled
-- dispatch resource never crashes the robbery flow; we just warn instead.
local function sendDispatchAlert(store)
    local ok, err = pcall(function()
        exports['srp_dispatch']:CreateAlert({
            title       = 'Store Robbery',
            code        = '10-90',
            description = store.name .. ' is being robbed',
            coords      = store.coords,
            jobs        = { 'police' },
            blip        = { sprite = 161, colour = 1, scale = 1.2, flash = true, length = 300 },
            priority    = 1,
        })
    end)
    if not ok then
        print(('[srp_robbery] WARNING: dispatch alert failed (is srp_dispatch running?): %s'):format(tostring(err)))
    end
end

-- ---------------------------------------------------------------------------
-- tryStart callback: decides whether a robbery may begin.
-- ---------------------------------------------------------------------------
lib.callback.register('srp_robbery:tryStart', function(source, storeId)
    local src = source

    -- Rate limit: reject rapid spam from one source.
    if not passesRateLimit(src) then
        return { allowed = false, reason = 'Slow down.' }
    end

    -- Validate the store id the client sent.
    if type(storeId) ~= 'number' then
        return { allowed = false, reason = 'Invalid store.' }
    end
    local store = Config.Stores[storeId]
    if not store then
        return { allowed = false, reason = 'Invalid store.' }
    end

    -- Player must exist (logged in / valid QB player).
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return { allowed = false, reason = 'Player not found.' }
    end

    -- Real server-side distance check.
    if not isPlayerNearStore(src, store) then
        return { allowed = false, reason = 'You are not close enough to the register.' }
    end

    local now = os.time()

    -- Global cooldown gate.
    if now < globalCooldownUntil then
        local remaining = globalCooldownUntil - now
        return { allowed = false, reason = ('Robberies are on cooldown (%ds).'):format(remaining) }
    end

    -- Per-store cooldown gate.
    if storeCooldownUntil[storeId] and now < storeCooldownUntil[storeId] then
        local remaining = storeCooldownUntil[storeId] - now
        return { allowed = false, reason = ('This store was recently robbed (%ds).'):format(remaining) }
    end

    -- Already being robbed by someone (including this player) right now.
    if activeRobberies[storeId] then
        return { allowed = false, reason = 'This store is already being robbed.' }
    end

    -- Minimum on-duty cops gate.
    local cops = countOnDutyCops()
    if cops < Config.MinCopsOnline then
        return { allowed = false, reason = ('Not enough police on duty (%d/%d).'):format(cops, Config.MinCopsOnline) }
    end

    -- All checks passed: lock the store to THIS citizenid and record the start time.
    activeRobberies[storeId] = {
        citizenid = Player.PlayerData.citizenid,
        startedAt = now,
        paid = false,
    }

    -- Apply the global cooldown immediately so starting one robbery blocks chaining another.
    globalCooldownUntil = now + Config.GlobalCooldown

    -- Notify police via dispatch (server-authoritative).
    sendDispatchAlert(store)

    return { allowed = true }
end)

-- ---------------------------------------------------------------------------
-- complete event: re-validates and pays out.
-- ---------------------------------------------------------------------------
RegisterNetEvent('srp_robbery:complete', function(storeId)
    local src = source

    -- Validate store id.
    if type(storeId) ~= 'number' then return end
    local store = Config.Stores[storeId]
    if not store then return end

    -- Player must exist.
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    -- There must be an active robbery for this store.
    local active = activeRobberies[storeId]
    if not active then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Robbery',
            description = 'This robbery is no longer active.',
            type = 'error',
        })
        return
    end

    -- The completer MUST be the same citizenid that started it. Reject hijack attempts.
    if active.citizenid ~= Player.PlayerData.citizenid then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Robbery',
            description = 'You did not start this robbery.',
            type = 'error',
        })
        return
    end

    -- Already paid out -> reject duplicate completes.
    if active.paid then return end

    -- Re-check real distance at completion (the player must still be at the register).
    if not isPlayerNearStore(src, store) then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Robbery',
            description = 'You left the register.',
            type = 'error',
        })
        return
    end

    -- Server decides the reward: random within bounds, then clamped to a positive integer.
    local rewardMin = math.max(0, math.floor(Config.RewardMin))
    local rewardMax = math.max(rewardMin, math.floor(Config.RewardMax))
    local reward = math.random(rewardMin, rewardMax)
    -- Defensive clamp in case config was edited to odd values.
    reward = math.max(0, math.min(reward, rewardMax))

    -- Mark paid BEFORE granting money so a race / double-fire cannot pay twice.
    active.paid = true

    Player.Functions.AddMoney('cash', reward, 'store-robbery')

    -- Set cooldowns and release the active lock.
    local now = os.time()
    storeCooldownUntil[storeId] = now + Config.StoreCooldown
    -- Global cooldown was already applied at start; refresh it from completion too.
    globalCooldownUntil = now + Config.GlobalCooldown
    activeRobberies[storeId] = nil

    -- Persist a log row for auditing / admin review.
    MySQL.insert.await(
        'INSERT INTO srp_robbery_log (citizenid, store, reward, created_at) VALUES (?, ?, ?, NOW())',
        { Player.PlayerData.citizenid, store.name, reward }
    )

    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Robbery',
        description = ('You got away with $%d.'):format(reward),
        type = 'success',
    })
end)

-- ---------------------------------------------------------------------------
-- cancel event: releases the active lock if the player aborts the progress bar.
-- Validates ownership so one player cannot cancel another player's robbery.
-- ---------------------------------------------------------------------------
RegisterNetEvent('srp_robbery:cancel', function(storeId)
    local src = source
    if type(storeId) ~= 'number' then return end

    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end

    local active = activeRobberies[storeId]
    if not active then return end

    -- Only the owner may release the lock, and only if it was never paid.
    if active.citizenid == Player.PlayerData.citizenid and not active.paid then
        activeRobberies[storeId] = nil
    end
end)

-- ---------------------------------------------------------------------------
-- Cleanup: if a player drops mid-robbery, release any store they had locked
-- and clear their rate-limit entry so memory does not leak.
-- ---------------------------------------------------------------------------
AddEventHandler('playerDropped', function()
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    local citizenid = Player and Player.PlayerData and Player.PlayerData.citizenid or nil

    if citizenid then
        for storeId, active in pairs(activeRobberies) do
            if active.citizenid == citizenid and not active.paid then
                activeRobberies[storeId] = nil
            end
        end
    end

    lastAttempt[src] = nil
end)
