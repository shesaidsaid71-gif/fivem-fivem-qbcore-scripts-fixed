-- srp_robbery / client/main.lua
-- Client side: registers an ox_target option on every store register, asks the SERVER for
-- permission to rob (callback), then runs a cancellable progress bar. The client never decides
-- rewards, cooldowns or cop counts -- it only renders UX and forwards the player's intent.

local QBCore = exports['qb-core']:GetCoreObject()

-- Guards against the player firing multiple robbery attempts at once on this client.
local isRobbing = false

-- Runs the full robbery flow for a given store index.
-- Step 1: ask the server if this is allowed (cops online, cooldowns, range).
-- Step 2: if allowed, run the progress bar; moving cancels it.
-- Step 3: if the bar completes, tell the server to finish + pay out (server re-validates everything).
local function attemptRobbery(storeId)
    if isRobbing then return end
    local store = Config.Stores[storeId]
    if not store then return end

    isRobbing = true

    -- Server is the authority: it checks player exists, distance, cooldowns and the cop gate.
    local res = lib.callback.await('srp_robbery:tryStart', false, storeId)

    if not res or not res.allowed then
        lib.notify({
            title = 'Robbery',
            description = (res and res.reason) or 'You cannot rob this store right now.',
            type = 'error',
        })
        isRobbing = false
        return
    end

    -- Cancellable bar: any movement / leaving the car aborts it. If aborted we simply do nothing,
    -- the server-side active state will naturally expire / can be re-attempted after cooldown logic.
    local completed = lib.progressBar({
        duration = Config.RobberyDuration,
        label = 'Robbing the register...',
        canCancel = true,
        disable = {
            move = true,
            car = true,
            combat = true,
        },
    })

    if completed then
        -- Server re-validates active ownership, range and pays the (server-decided) reward.
        TriggerServerEvent('srp_robbery:complete', storeId)
    else
        lib.notify({
            title = 'Robbery',
            description = 'You stopped robbing the register.',
            type = 'inform',
        })
        -- Let the server release the active lock so the store is not stuck "being robbed".
        TriggerServerEvent('srp_robbery:cancel', storeId)
    end

    isRobbing = false
end

-- Build the ox_target zones once the resource starts / player is loaded.
local zonesRegistered = false

local function registerStoreTargets()
    if zonesRegistered then return end
    zonesRegistered = true

    for storeId, store in ipairs(Config.Stores) do
        exports.ox_target:addBoxZone({
            coords = store.coords,
            size = store.zoneSize or vector3(1.6, 1.6, 2.0),
            rotation = store.heading or 0.0,
            debug = false,
            options = {
                {
                    name = ('srp_robbery_%d'):format(storeId),
                    icon = 'fa-solid fa-sack-dollar',
                    label = 'Rob the register',
                    -- Capture storeId per option so each zone triggers its own store.
                    onSelect = function()
                        attemptRobbery(storeId)
                    end,
                    -- Light client-side distance gate purely for UX; the SERVER does the real check.
                    distance = 2.0,
                },
            },
        })
    end
end

-- Register on resource start and on player load so targets exist after a /restart or relog.
AddEventHandler('onResourceStart', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    if LocalPlayer.state.isLoggedIn then
        registerStoreTargets()
    end
end)

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function()
    registerStoreTargets()
end)

-- If the player is already loaded when this script initialises (e.g. resource restart), register now.
CreateThread(function()
    if LocalPlayer.state.isLoggedIn then
        registerStoreTargets()
    end
end)
