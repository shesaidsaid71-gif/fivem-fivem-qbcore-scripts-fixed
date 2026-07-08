--[[
    srp_dispatch / client/main.lua
    Receives alerts from the server, draws temporary flashing blips, and runs the
    NUI MDT panel (/mdt). The client is purely presentational: it never decides
    money, rewards, or who is eligible — the server already filtered recipients.

    NUI MESSAGE PROTOCOL (client -> NUI via SendNUIMessage):
      { action = 'open',  calls = { ...publicCall } }   -- open the MDT and render the list
      { action = 'setCalls', calls = { ... } }          -- refresh the list while open
    NUI -> client (RegisterNUICallback): 'waypoint', 'respond', 'close', 'closeMdt'.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- Local mirror of active calls, keyed by id, used to render the MDT and manage blips.
local activeCalls = {}
-- Map of callId -> blip handle so we can remove the temporary blip later.
local callBlips = {}
local mdtOpen = false

-- ---------------------------------------------------------------------------
-- Eligibility (mirrors server, used only to avoid rendering for the wrong job)
-- ---------------------------------------------------------------------------
local function isEmergencyOnDuty()
    local pd = QBCore.Functions.GetPlayerData()
    if not pd or not pd.job then return false end
    if not Config.EmergencyJobs[pd.job.name] then return false end
    return pd.job.onduty == true
end

-- ---------------------------------------------------------------------------
-- Blip handling
-- ---------------------------------------------------------------------------

-- Create a temporary, optionally-flashing blip for a call and schedule its removal.
local function addCallBlip(call)
    if callBlips[call.id] then
        RemoveBlip(callBlips[call.id])
        callBlips[call.id] = nil
    end

    local b = call.blip or {}
    local blip = AddBlipForCoord(call.coords.x, call.coords.y, call.coords.z)
    SetBlipSprite(blip, b.sprite or 161)
    SetBlipColour(blip, b.colour or 1)
    SetBlipScale(blip, b.scale or 1.2)
    SetBlipAsShortRange(blip, false)
    if b.flash then
        SetBlipFlashes(blip, true)
    end
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(call.title or 'Dispatch')
    EndTextCommandSetBlipName(blip)

    callBlips[call.id] = blip

    -- Auto-remove after blip.length seconds (the call may still exist in the MDT).
    local length = b.length or 300
    CreateThread(function()
        Wait(length * 1000)
        if callBlips[call.id] == blip then
            RemoveBlip(blip)
            callBlips[call.id] = nil
        end
    end)
end

local function removeCallBlip(callId)
    if callBlips[callId] then
        RemoveBlip(callBlips[callId])
        callBlips[callId] = nil
    end
end

-- Push the current active-call list into the NUI (only matters while it is open).
local function refreshMdt()
    if not mdtOpen then return end
    local list = {}
    for _, c in pairs(activeCalls) do
        list[#list + 1] = c
    end
    table.sort(list, function(a, b) return a.id > b.id end)
    SendNUIMessage({ action = 'setCalls', calls = list })
end

-- ---------------------------------------------------------------------------
-- Net events from the server
-- ---------------------------------------------------------------------------

-- A new alert arrived: store it, blip it, notify the responder.
RegisterNetEvent('srp_dispatch:client:newAlert', function(call)
    if type(call) ~= 'table' or not call.id then return end
    activeCalls[call.id] = call
    addCallBlip(call)

    local priorityLabel = (Config.Priorities[call.priority] and Config.Priorities[call.priority].label) or '—'
    lib.notify({
        title = ('Dispatch %s'):format(call.code ~= '' and call.code or ''),
        description = ('[%s] %s\n%s'):format(priorityLabel, call.title, call.description),
        type = 'inform',
        duration = 8000,
    })

    refreshMdt()
end)

-- A call was updated (e.g. someone responded): merge and re-render.
RegisterNetEvent('srp_dispatch:client:updateCall', function(call)
    if type(call) ~= 'table' or not call.id then return end
    activeCalls[call.id] = call
    refreshMdt()
end)

-- A call was closed: drop it from the list and remove its blip.
RegisterNetEvent('srp_dispatch:client:closeCall', function(callId)
    callId = tonumber(callId)
    if not callId then return end
    activeCalls[callId] = nil
    removeCallBlip(callId)
    refreshMdt()
end)

-- ---------------------------------------------------------------------------
-- MDT open / close
-- ---------------------------------------------------------------------------

local function openMdt()
    if not isEmergencyOnDuty() then
        lib.notify({ title = 'MDT', description = 'You must be an on-duty emergency worker.', type = 'error' })
        return
    end

    -- Pull the authoritative active-call list from the server before rendering.
    local calls = lib.callback.await('srp_dispatch:getCalls', false)
    calls = calls or {}

    -- Sync our local mirror + blips with the server's view.
    local seen = {}
    for _, c in ipairs(calls) do
        activeCalls[c.id] = c
        seen[c.id] = true
        if not callBlips[c.id] then
            addCallBlip(c)
        end
    end

    mdtOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open', calls = calls })
end

local function closeMdt()
    mdtOpen = false
    SetNuiFocus(false, false)
end

-- ---------------------------------------------------------------------------
-- NUI callbacks (the panel asks the client to act)
-- ---------------------------------------------------------------------------

-- Set a GPS waypoint to a call's coords.
RegisterNUICallback('waypoint', function(data, cb)
    local call = data and data.id and activeCalls[tonumber(data.id)]
    if call and call.coords then
        SetNewWaypoint(call.coords.x + 0.0, call.coords.y + 0.0)
        lib.notify({ title = 'MDT', description = 'Waypoint set.', type = 'success' })
    end
    cb('ok')
end)

-- Tell the server this player is responding (server validates distance + duty).
RegisterNUICallback('respond', function(data, cb)
    if data and data.id then
        TriggerServerEvent('srp_dispatch:server:respond', tonumber(data.id))
    end
    cb('ok')
end)

-- Ask the server to close the call (server validates duty + cooldown).
RegisterNUICallback('close', function(data, cb)
    if data and data.id then
        TriggerServerEvent('srp_dispatch:server:close', tonumber(data.id))
    end
    cb('ok')
end)

-- Release NUI focus when the panel's own close button is pressed.
RegisterNUICallback('closeMdt', function(_, cb)
    closeMdt()
    cb('ok')
end)

-- ---------------------------------------------------------------------------
-- Command + keybind
-- ---------------------------------------------------------------------------

RegisterCommand(Config.MDTCommand, function()
    if mdtOpen then
        closeMdt()
    else
        openMdt()
    end
end, false)

-- Let players rebind the MDT key in FiveM's Key Bindings menu.
RegisterKeyMapping(Config.MDTCommand, 'Open the dispatch MDT', 'keyboard', Config.MDTKey)

-- Safety: drop focus + blips on resource stop so a reload never leaves a stuck cursor.
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if mdtOpen then
        SetNuiFocus(false, false)
    end
    for id in pairs(callBlips) do
        removeCallBlip(id)
    end
end)
