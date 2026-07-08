--[[
    srp_inventory - client/main.lua
    --------------------------------------------------------------------------
    Thin NUI bridge. The client NEVER decides inventory contents; it only:
      1. Opens the UI on a keybind, requesting the authoritative state.
      2. Forwards user INTENTS (move/use/drop/give/useHotbar/close) to the server.
      3. Pushes whatever state the server returns back into the React app.

    Message protocol (Lua -> NUI), via SendNUIMessage:
        { action = 'setState', state = <InventoryState> }  -- replace whole UI state
        { action = 'open' }                                 -- show the UI shell
        { action = 'close' }                                -- hide the UI shell

    NUI callbacks (NUI -> Lua), registered below:
        move      { fromContainer, fromSlot, toContainer, toSlot, count }
        useItem   { container, slot }
        dropItem  { container, slot, count }
        giveItem  { container, slot, count }
        useHotbar { index }
        close     {}
]]

local isOpen = false

-- Request fresh state from the server and open the NUI.
local function OpenInventory()
    if isOpen then return end

    -- Pull the server-authoritative snapshot before showing anything.
    local state = lib.callback.await('srp_inventory:getState', false)
    if not state then
        lib.notify({ title = 'Inventory', description = 'Could not load your inventory.', type = 'error' })
        return
    end

    isOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ action = 'open' })
    SendNUIMessage({ action = 'setState', state = state })
end

-- Hide the NUI and release focus. Safe to call multiple times.
local function CloseInventory()
    if not isOpen then return end
    isOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

-- Server pushes a new authoritative state whenever the inventory changes.
RegisterNetEvent('srp_inventory:client:setState', function(state)
    if not state then return end
    -- Only forward to the NUI while it is open (no point updating a hidden UI).
    if isOpen then
        SendNUIMessage({ action = 'setState', state = state })
    end
end)

-- ============================================================================
-- Keybinds
-- ============================================================================

-- Toggle command bound to the configured key (default 'I'); rebindable in pause menu.
RegisterCommand('srp_inventory_toggle', function()
    if isOpen then
        CloseInventory()
    else
        OpenInventory()
    end
end, false)
RegisterKeyMapping('srp_inventory_toggle', 'Open Inventory', 'keyboard', Config.OpenKey)

-- Number keys 1..5 trigger the matching hotbar slot without opening the UI.
local hotbarKeys = { '1', '2', '3', '4', '5' }
for index, key in ipairs(hotbarKeys) do
    local cmd = ('srp_inventory_hotbar_%d'):format(index)
    RegisterCommand(cmd, function()
        -- Don't fire hotbar keys while typing in a text field / the UI has focus.
        if isOpen then return end
        TriggerServerEvent('srp_inventory:server:useHotbar', { index = index })
    end, false)
    RegisterKeyMapping(cmd, ('Use Hotbar Slot %d'):format(index), 'keyboard', key)
end

-- ============================================================================
-- NUI callbacks — forward intents to the SERVER (which validates & responds)
-- ============================================================================

-- Move / swap / split. Server returns authoritative state via setState.
RegisterNUICallback('move', function(data, cb)
    TriggerServerEvent('srp_inventory:server:move', {
        fromContainer = data.fromContainer,
        fromSlot = data.fromSlot,
        toContainer = data.toContainer,
        toSlot = data.toSlot,
        count = data.count
    })
    cb({ ok = true })
end)

RegisterNUICallback('useItem', function(data, cb)
    TriggerServerEvent('srp_inventory:server:use', {
        container = data.container or 'player',
        slot = data.slot
    })
    cb({ ok = true })
end)

RegisterNUICallback('dropItem', function(data, cb)
    TriggerServerEvent('srp_inventory:server:drop', {
        container = data.container or 'player',
        slot = data.slot,
        count = data.count
    })
    cb({ ok = true })
end)

RegisterNUICallback('giveItem', function(data, cb)
    TriggerServerEvent('srp_inventory:server:give', {
        container = data.container or 'player',
        slot = data.slot,
        count = data.count
    })
    cb({ ok = true })
end)

RegisterNUICallback('useHotbar', function(data, cb)
    TriggerServerEvent('srp_inventory:server:useHotbar', { index = data.index })
    cb({ ok = true })
end)

-- The React app calls this on Escape or close button.
RegisterNUICallback('close', function(_, cb)
    CloseInventory()
    cb({ ok = true })
end)

-- ============================================================================
-- ox_target example: a "stash"-style point that just opens the inventory.
-- Demonstrates the required ox_target dependency; harmless if the entity is absent.
-- ============================================================================

CreateThread(function()
    -- Add a usable zone near the default spawn so the resource has a visible entry point.
    -- Coordinates picked at the Legion Square area; adjust freely in your server.
    exports.ox_target:addBoxZone({
        coords = vec3(25.7, -1347.3, 29.5),
        size = vec3(1.5, 1.5, 2.0),
        rotation = 0.0,
        options = {
            {
                name = 'srp_inventory_open',
                icon = 'fas fa-box-open',
                label = 'Open Inventory',
                onSelect = function()
                    OpenInventory()
                end
            }
        }
    })
end)

-- Safety: if the resource is stopped while open, always release NUI focus.
AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() and isOpen then
        SetNuiFocus(false, false)
    end
end)
