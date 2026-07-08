--[[
    srp_dispatch / server/main.lua
    Authoritative dispatch core. Owns the alert table, persists every call to the DB,
    decides who receives each alert, and exposes the CreateAlert export.

    SECURITY MODEL (read me):
      * The SERVER assigns the call id, timestamps, and status. Clients never set these.
      * Every net event validates the Player exists, is on-duty & emergency, is rate-limited
        via a per-source cooldown table, and (for "respond") passes a server-side distance check.
      * All strings/numbers coming from a caller are clamped/sanitised before storage or relay.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- In-memory active calls, keyed by numeric call id. Mirrors the dispatch_calls table.
local Calls = {}
local nextCallId = 0

-- Per-source cooldown timestamps (ms) to rate-limit respond/close spam.
local Cooldowns = {}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Trim and length-cap an untrusted string. Returns a clean string (never nil).
local function sanitizeString(value, fallback)
    if type(value) ~= 'string' then
        return fallback or ''
    end
    -- Strip control chars that could break the NUI / DB, then cap length.
    value = value:gsub('[%z\1-\31]', ' ')
    if #value > Config.Limits.MaxStringLen then
        value = value:sub(1, Config.Limits.MaxStringLen)
    end
    return value
end

-- Clamp a number into [min, max] with a fallback for bad input.
local function clampNumber(value, min, max, fallback)
    if type(value) ~= 'number' or value ~= value then -- value ~= value catches NaN
        return fallback
    end
    if value < min then return min end
    if value > max then return max end
    return value
end

-- Return true if the source is allowed past its per-source cooldown gate.
local function passCooldown(src)
    local now = GetGameTimer()
    local last = Cooldowns[src]
    if last and (now - last) < Config.RespondCooldown then
        return false
    end
    Cooldowns[src] = now
    return true
end

-- Validate a connected source maps to a real on-duty emergency player.
-- Returns the Player object or nil.
local function getEmergencyPlayer(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return nil end
    local job = Player.PlayerData.job
    if not job or not Config.EmergencyJobs[job.name] then return nil end
    if not job.onduty then return nil end
    return Player
end

-- Build the trimmed, client-safe view of a call (no internal-only fields leak).
local function publicCall(call)
    return {
        id          = call.id,
        code        = call.code,
        title       = call.title,
        description = call.description,
        coords      = call.coords,
        priority    = call.priority,
        status      = call.status,
        jobs        = call.jobs,
        blip        = call.blip,
        createdAt   = call.createdAt,
        responders  = call.responders,
    }
end

-- Iterate all online QBCore players and return the sources whose job is in `jobs`
-- AND who are on-duty. This is how we decide alert recipients (never trust client).
local function getRecipients(jobs)
    -- Turn the jobs array into a lookup set for O(1) membership tests.
    local wanted = {}
    for _, j in ipairs(jobs) do wanted[j] = true end

    local recipients = {}
    for _, Player in pairs(QBCore.Functions.GetQBPlayers()) do
        local job = Player.PlayerData.job
        if job and wanted[job.name] and job.onduty then
            recipients[#recipients + 1] = Player.PlayerData.source
        end
    end
    return recipients
end

-- ---------------------------------------------------------------------------
-- Persistence
-- ---------------------------------------------------------------------------

-- Insert a freshly-created call into dispatch_calls. Fire-and-forget; the in-memory
-- table is the source of truth for live behaviour, the DB is the audit log.
local function persistCall(call)
    MySQL.insert('INSERT INTO dispatch_calls (id, code, title, description, x, y, z, jobs, priority, status, created_at) ' ..
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW())', {
        call.id,
        call.code,
        call.title,
        call.description,
        call.coords.x,
        call.coords.y,
        call.coords.z,
        json.encode(call.jobs),
        call.priority,
        call.status,
    })
end

-- Update a call's status (e.g. 'enroute', 'closed') in the DB.
-- Because the live `id` resets on restart, scope the update to the most recent
-- matching row (highest row_id) so older history rows are never touched.
local function persistStatus(id, status)
    MySQL.update([[
        UPDATE dispatch_calls
        SET status = ?
        WHERE row_id = (
            SELECT row_id FROM (
                SELECT row_id FROM dispatch_calls WHERE id = ? ORDER BY row_id DESC LIMIT 1
            ) AS latest
        )
    ]], { status, id })
end

-- ---------------------------------------------------------------------------
-- CreateAlert export (PUBLIC CONTRACT — must match srp_robbery consumer)
-- ---------------------------------------------------------------------------
--[[
    exports['srp_dispatch']:CreateAlert({
        title, code, description, coords (vector3), jobs, blip, priority
    })
    Returns: numeric call id (or nil on hard failure).
]]
local function CreateAlert(data)
    -- Defensive: a caller could pass garbage. Never throw — return nil so pcall callers cope.
    if type(data) ~= 'table' then
        print('[srp_dispatch] CreateAlert called with non-table data; ignored.')
        return nil
    end

    -- coords is mandatory and must be a usable vector3-like value.
    local coords = data.coords
    if type(coords) ~= 'vector3' then
        -- Accept a plain table {x,y,z} too, for resilience.
        if type(coords) == 'table' and coords.x and coords.y and coords.z then
            coords = vector3(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
        else
            print('[srp_dispatch] CreateAlert called without valid coords; ignored.')
            return nil
        end
    end

    -- Normalise / sanitise every field the caller supplied. SERVER owns the result.
    local jobs = data.jobs
    if type(jobs) ~= 'table' or #jobs == 0 then
        jobs = Config.DefaultAlertJobs
    end

    local inBlip = type(data.blip) == 'table' and data.blip or {}
    local blip = {
        sprite = clampNumber(inBlip.sprite, 1, 826, Config.DefaultBlip.sprite),
        colour = clampNumber(inBlip.colour, 0, 85, Config.DefaultBlip.colour),
        scale  = clampNumber(inBlip.scale, Config.Limits.BlipScaleMin, Config.Limits.BlipScaleMax, Config.DefaultBlip.scale),
        flash  = inBlip.flash ~= nil and (inBlip.flash and true or false) or Config.DefaultBlip.flash,
        length = math.floor(clampNumber(inBlip.length, Config.Limits.BlipLengthMin, Config.Limits.BlipLengthMax, Config.DefaultBlip.length)),
    }

    nextCallId = nextCallId + 1
    local call = {
        id          = nextCallId,
        title       = sanitizeString(data.title, 'Emergency'),
        code        = sanitizeString(data.code, ''),
        description = sanitizeString(data.description, 'No details provided'),
        coords      = coords,
        jobs        = jobs,
        blip        = blip,
        priority    = math.floor(clampNumber(data.priority, 1, 3, 2)),
        status      = 'pending',
        createdAt   = os.time(),
        responders  = {},
    }

    Calls[call.id] = call
    persistCall(call)

    -- Relay to every eligible recipient. The payload mirrors the blip contract so the
    -- client can place the temporary blip without extra round-trips.
    local recipients = getRecipients(jobs)
    local payload = publicCall(call)
    for _, src in ipairs(recipients) do
        TriggerClientEvent('srp_dispatch:client:newAlert', src, payload)
    end

    -- Trim memory if we somehow exceed the ceiling (keep newest ids).
    -- Closed/old calls are pruned lazily here; the DB still holds the full history.
    local activeCount = 0
    for _ in pairs(Calls) do activeCount = activeCount + 1 end
    if activeCount > Config.Limits.MaxActiveCalls then
        for id, c in pairs(Calls) do
            if c.status == 'closed' then
                Calls[id] = nil
            end
        end
    end

    return call.id
end

exports('CreateAlert', CreateAlert)

-- ---------------------------------------------------------------------------
-- Net events
-- ---------------------------------------------------------------------------

-- Responder attaches to a call -> status becomes 'enroute', everyone is updated.
RegisterNetEvent('srp_dispatch:server:respond', function(callId)
    local src = source

    if not passCooldown(src) then return end

    local Player = getEmergencyPlayer(src)
    if not Player then return end

    -- Validate the call id is a real, open call.
    callId = tonumber(callId)
    if not callId then return end
    local call = Calls[callId]
    if not call or call.status == 'closed' then return end

    -- SERVER-SIDE distance check: the responder must actually be near the scene.
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then
        local pcoords = GetEntityCoords(ped)
        if #(pcoords - call.coords) > Config.RespondMaxDistance then
            TriggerClientEvent('ox_lib:notify', src, {
                title = 'Dispatch',
                description = 'You are too far from this call to respond.',
                type = 'error',
            })
            return
        end
    end

    -- Record the responder once (citizenid keyed so a player cannot inflate the count).
    local cid = Player.PlayerData.citizenid
    if not call.responders[cid] then
        call.responders[cid] = {
            name = ('%s %s'):format(Player.PlayerData.charinfo.firstname or '', Player.PlayerData.charinfo.lastname or ''),
            job  = Player.PlayerData.job.name,
        }
    end

    if call.status == 'pending' then
        call.status = 'enroute'
        persistStatus(call.id, 'enroute')
    end

    -- Broadcast the updated call to all currently-eligible recipients.
    local payload = publicCall(call)
    for _, dst in ipairs(getRecipients(call.jobs)) do
        TriggerClientEvent('srp_dispatch:client:updateCall', dst, payload)
    end

    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Dispatch',
        description = ('Responding to call #%d'):format(call.id),
        type = 'inform',
    })
end)

-- Close a call -> status 'closed', persisted, removed from clients' active lists.
RegisterNetEvent('srp_dispatch:server:close', function(callId)
    local src = source

    if not passCooldown(src) then return end

    local Player = getEmergencyPlayer(src)
    if not Player then return end

    callId = tonumber(callId)
    if not callId then return end
    local call = Calls[callId]
    if not call or call.status == 'closed' then return end

    call.status = 'closed'
    persistStatus(call.id, 'closed')

    -- Tell every recipient to drop the call from their MDT/blips.
    for _, dst in ipairs(getRecipients(call.jobs)) do
        TriggerClientEvent('srp_dispatch:client:closeCall', dst, call.id)
    end

    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Dispatch',
        description = ('Call #%d closed.'):format(call.id),
        type = 'success',
    })
end)

-- ---------------------------------------------------------------------------
-- Callback: active calls for the requesting on-duty responder
-- ---------------------------------------------------------------------------
lib.callback.register('srp_dispatch:getCalls', function(source)
    local Player = getEmergencyPlayer(source)
    if not Player then return {} end

    local jobName = Player.PlayerData.job.name

    -- Only hand back calls that target this responder's job and are still open.
    local result = {}
    for _, call in pairs(Calls) do
        if call.status ~= 'closed' then
            for _, j in ipairs(call.jobs) do
                if j == jobName then
                    result[#result + 1] = publicCall(call)
                    break
                end
            end
        end
    end

    -- Newest first.
    table.sort(result, function(a, b) return a.id > b.id end)
    return result
end)

-- ---------------------------------------------------------------------------
-- Admin test command
-- ---------------------------------------------------------------------------
-- /testalert fires a sample alert so a reviewer can see the full pipeline work.
-- Gated by QBCore admin permission so random players cannot spam dispatch.
QBCore.Commands.Add('testalert', 'Fire a sample dispatch alert (admin only)', {}, false, function(source)
    local src = source

    if not QBCore.Functions.HasPermission(src, Config.TestAlertPermission) then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Dispatch',
            description = 'You do not have permission to use this.',
            type = 'error',
        })
        return
    end

    -- Anchor the sample call to the admin's current position so they can see the blip.
    local coords = vector3(25.7, -1347.3, 29.49) -- fallback: the Strawberry 24/7
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then
        coords = GetEntityCoords(ped)
    end

    local id = CreateAlert({
        title       = 'Store Robbery',
        code        = '10-90',
        description = 'TEST: A 24/7 store is being robbed.',
        coords      = coords,
        jobs        = { 'police', 'sheriff' },
        blip        = { sprite = 161, colour = 1, scale = 1.2, flash = true, length = 120 },
        priority    = 1,
    })

    if id then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Dispatch',
            description = ('Test alert sent (call #%d).'):format(id),
            type = 'success',
        })
    end
end, Config.TestAlertPermission)

-- Clean up cooldown entries when a player drops, so the table cannot grow forever.
AddEventHandler('playerDropped', function()
    local src = source
    Cooldowns[src] = nil
end)
