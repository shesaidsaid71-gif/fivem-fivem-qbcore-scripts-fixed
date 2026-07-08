--[[
    srp_banking - client/main.lua
    Builds ox_target interactions for ATM props and bank zones, opens the NUI, and
    relays UI actions to the server through ox_lib callbacks.

    IMPORTANT: the client is a "dumb terminal" here. It only renders balances the SERVER
    returns and forwards user intent. It never decides money values; the server is authoritative.
]]

-- Tracks whether the NUI is currently focused so we don't double-open or leave focus stuck.
local uiOpen = false

-- Remembers which kind of terminal the player used (for the header label only). Cosmetic.
local activeLabel = 'Bank Terminal'

--- Releases NUI focus and tells the page to hide itself. Safe to call multiple times.
local function closeUI()
    if not uiOpen then return end
    uiOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

--- Opens the banking NUI with a header label. The page then asks for data via the getData callback.
local function openUI(label)
    if uiOpen then return end
    activeLabel = label or 'Bank Terminal'
    uiOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'open',
        label = activeLabel,
        allowTransfer = Config.AllowTransfer,
        maxTransaction = Config.MaxTransaction,
        maxTransfer = Config.MaxTransfer,
    })
end

-- ---------------------------------------------------------------------------
-- ox_target setup
-- ---------------------------------------------------------------------------

CreateThread(function()
    -- Attach "Use ATM" to every configured ATM prop model. addEntity hashes model names for us
    -- but we normalise to hashes to be safe across joaat name/string inputs.
    local atmModels = {}
    for _, model in ipairs(Config.AtmProps) do
        atmModels[#atmModels + 1] = type(model) == 'string' and joaat(model) or model
    end

    exports.ox_target:addModel(atmModels, {
        {
            name = 'srp_banking_use_atm',
            icon = 'fas fa-credit-card',
            label = 'Use ATM',
            distance = Config.UseDistance,
            onSelect = function()
                openUI('ATM')
            end,
        },
    })

    -- Attach "Open bank" sphere zones to each bank location.
    for i, bank in ipairs(Config.BankLocations) do
        exports.ox_target:addSphereZone({
            coords = bank.coords,
            radius = 1.5,
            debug = false,
            options = {
                {
                    name = ('srp_banking_open_bank_%d'):format(i),
                    icon = 'fas fa-building-columns',
                    label = 'Open bank',
                    distance = Config.UseDistance,
                    onSelect = function()
                        openUI(bank.label)
                    end,
                },
            },
        })
    end
end)

-- ---------------------------------------------------------------------------
-- NUI callbacks
--
-- Message protocol (client -> server uses ox_lib callbacks, all server-validated):
--   getData            -> returns { cash, bank, history }
--   deposit  { amount } -> returns { ok, cash, bank, reason }
--   withdraw { amount } -> returns { ok, cash, bank, reason }
--   transfer { target, amount } -> returns { ok, cash, bank, reason }
--   close               -> releases focus only, no server call
-- ---------------------------------------------------------------------------

RegisterNUICallback('getData', function(_, cb)
    local data = lib.callback.await('srp_banking:getData', false)
    cb(data or { cash = 0, bank = 0, history = {} })
end)

RegisterNUICallback('deposit', function(data, cb)
    -- The client passes the raw amount; the server re-validates and clamps it.
    local res = lib.callback.await('srp_banking:deposit', false, data and data.amount)
    cb(res or { ok = false, reason = 'No response' })
end)

RegisterNUICallback('withdraw', function(data, cb)
    local res = lib.callback.await('srp_banking:withdraw', false, data and data.amount)
    cb(res or { ok = false, reason = 'No response' })
end)

RegisterNUICallback('transfer', function(data, cb)
    local res = lib.callback.await('srp_banking:transfer', false, data and data.target, data and data.amount)
    cb(res or { ok = false, reason = 'No response' })
end)

RegisterNUICallback('close', function(_, cb)
    closeUI()
    cb('ok')
end)

-- Server can push an inbound-transfer notification; we just forward to ox_lib notify.
RegisterNetEvent('srp_banking:notify', function(payload)
    lib.notify(payload)
end)

-- Safety: if the resource stops while the UI is open, release focus so the player isn't locked.
AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then
        SetNuiFocus(false, false)
    end
end)
