--[[
    srp_delivery - client/main.lua
    CLIENT side of the delivery job (presentation + input only).

    What it does:
      - Spawns the job NPC ped and registers ox_target options ("Start shift" / "End shift").
      - Asks the server (via lib.callback) to start a route; the SERVER returns the stops.
      - Guides the player to each stop with an ox_lib blip + a GTA marker, runs a
        lib.progressBar at the stop, then tells the server "I finished stop N".
      - Renders payout/XP/level feedback the SERVER reports back.

    What it does NOT do:
      - It never computes money or XP and never decides whether a delivery is valid.
        All authority lives in server/main.lua; this file only reflects server results.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- ====================================================================================
-- Local state (display only)
-- ====================================================================================

local jobPed = nil          -- handle of the spawned NPC ped
local onShift = false       -- true while a route is active
local routeStops = {}       -- list of { x, y, z, w } received from the server
local currentStop = 0       -- index of the stop we are currently heading to
local stopBlip = nil        -- ox_lib blip handle for the active stop

-- ====================================================================================
-- Blip / marker helpers
-- ====================================================================================

-- Remove the active stop blip if one exists.
local function clearStopBlip()
    if stopBlip then
        RemoveBlip(stopBlip)
        stopBlip = nil
    end
end

-- Create a route blip for the given stop coords and put a waypoint-style marker there.
local function setStopBlip(stop)
    clearStopBlip()
    stopBlip = AddBlipForCoord(stop.x, stop.y, stop.z)
    SetBlipSprite(stopBlip, 478)        -- package icon
    SetBlipColour(stopBlip, 5)          -- yellow
    SetBlipScale(stopBlip, 0.9)
    SetBlipRoute(stopBlip, true)        -- draw a GPS route to the stop
    SetBlipRouteColour(stopBlip, 5)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Delivery Drop-off')
    EndTextCommandSetBlipName(stopBlip)
end

-- ====================================================================================
-- Delivery flow
-- ====================================================================================

-- Background loop that draws the marker at the active stop and triggers the drop-off
-- when the player stands in it and presses [E]. Runs only while on shift.
local function startDeliveryLoop()
    CreateThread(function()
        while onShift and currentStop > 0 do
            local stop = routeStops[currentStop]
            if not stop then break end

            local ped = PlayerPedId()
            local pcoords = GetEntityCoords(ped)
            local target = vector3(stop.x, stop.y, stop.z)
            local dist = #(pcoords - target)

            local sleep = 1000
            if dist < 50.0 then
                sleep = 0
                -- Cylinder marker at the drop-off point.
                DrawMarker(1, stop.x, stop.y, stop.z - 1.0, 0.0, 0.0, 0.0,
                    0.0, 0.0, 0.0, 2.0, 2.0, 1.0, 255, 200, 0, 120,
                    false, false, 2, false, nil, nil, false)

                if dist < 2.5 then
                    lib.showTextUI('[E] Drop off package')
                    if IsControlJustReleased(0, 38) then -- E
                        lib.hideTextUI()

                        -- Local progress bar; server still re-validates everything.
                        local ok = lib.progressBar({
                            duration = 4000,
                            label = 'Dropping off package',
                            canCancel = true,
                            disable = { move = true, car = true, combat = true }
                        })

                        if ok then
                            -- Tell the server which stop we believe we finished.
                            -- The server decides reward/validity; we only render the result.
                            local res = lib.callback.await('srp_delivery:deliver', false, currentStop)

                            if res and res.ok then
                                lib.notify({
                                    title = 'Delivery',
                                    description = ('Package delivered. Earned $%d (Lvl %d).'):format(res.payout, res.level),
                                    type = 'success'
                                })

                                if res.finished then
                                    -- Route complete: show bonus and reset to idle.
                                    lib.notify({
                                        title = 'Route complete',
                                        description = ('Bonus $%d paid to your bank.'):format(res.bonus),
                                        type = 'success'
                                    })
                                    clearStopBlip()
                                    onShift = false
                                    currentStop = 0
                                    routeStops = {}
                                    break
                                else
                                    -- Advance to the next stop the server assigned.
                                    currentStop = res.nextStop
                                    setStopBlip(routeStops[currentStop])
                                end
                            else
                                -- Server rejected the delivery (distance/cooldown/skip/etc.).
                                lib.notify({
                                    title = 'Delivery',
                                    description = 'Delivery could not be confirmed. Try again.',
                                    type = 'error'
                                })
                            end
                        end
                    end
                else
                    lib.hideTextUI()
                end
            end

            Wait(sleep)
        end

        lib.hideTextUI()
    end)
end

-- Ask the server to start a shift. The server returns the route or false.
local function startShift()
    if onShift then
        lib.notify({ title = 'Delivery', description = 'You are already on a shift.', type = 'inform' })
        return
    end

    local data = lib.callback.await('srp_delivery:start', false)
    if not data or not data.stops or #data.stops == 0 then
        lib.notify({ title = 'Delivery', description = 'Could not start a shift right now.', type = 'error' })
        return
    end

    routeStops = data.stops
    currentStop = 1
    onShift = true

    lib.notify({
        title = 'Shift started',
        description = ('Level %d. Deliver %d packages. Good luck!'):format(data.level, #routeStops),
        type = 'inform'
    })

    setStopBlip(routeStops[currentStop])
    startDeliveryLoop()
end

-- End the current shift early (server clears its route state too).
local function endShift()
    if not onShift then
        lib.notify({ title = 'Delivery', description = 'You are not on a shift.', type = 'inform' })
        return
    end

    lib.callback.await('srp_delivery:end', false)
    onShift = false
    currentStop = 0
    routeStops = {}
    clearStopBlip()
    lib.hideTextUI()
    lib.notify({ title = 'Delivery', description = 'Shift ended.', type = 'inform' })
end

-- ====================================================================================
-- NPC ped + ox_target setup
-- ====================================================================================

local function spawnPed()
    local model = Config.Ped.model
    RequestModel(model)
    local timeout = 0
    while not HasModelLoaded(model) and timeout < 100 do
        Wait(50)
        timeout = timeout + 1
    end
    if not HasModelLoaded(model) then return end

    local c = Config.Ped.coords
    jobPed = CreatePed(4, model, c.x, c.y, c.z - 1.0, c.w, false, true)
    SetEntityInvincible(jobPed, true)
    SetBlockingOfNonTemporaryEvents(jobPed, true)
    FreezeEntityPosition(jobPed, true)
    SetModelAsNoLongerNeeded(model)

    -- A static map blip for the job location.
    local b = AddBlipForCoord(c.x, c.y, c.z)
    SetBlipSprite(b, 478)
    SetBlipColour(b, 5)
    SetBlipScale(b, 0.8)
    SetBlipAsShortRange(b, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Delivery Job')
    EndTextCommandSetBlipName(b)

    -- ox_target options on the ped.
    exports.ox_target:addLocalEntity(jobPed, {
        {
            name = 'srp_delivery_start',
            icon = 'fas fa-box',
            label = 'Start shift',
            onSelect = startShift,
            canInteract = function() return not onShift end
        },
        {
            name = 'srp_delivery_end',
            icon = 'fas fa-circle-stop',
            label = 'End shift',
            onSelect = endShift,
            canInteract = function() return onShift end
        }
    })
end

-- ====================================================================================
-- Lifecycle
-- ====================================================================================

CreateThread(function()
    -- Wait until the player is fully loaded before spawning the ped.
    while not LocalPlayer.state.isLoggedIn do
        Wait(500)
    end
    spawnPed()
end)

-- Clean up the ped + blips on resource stop to avoid orphaned entities.
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    if jobPed and DoesEntityExist(jobPed) then
        DeleteEntity(jobPed)
    end
    clearStopBlip()
    lib.hideTextUI()
end)
