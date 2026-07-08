--[[
    srp_inventory - server/main.lua  (AUTHORITATIVE)
    --------------------------------------------------------------------------
    The server owns every inventory. Clients send INTENTS (move/use/drop/give);
    the server validates them against Config (slot ranges, item existence, counts,
    stackable rules and the weight cap), mutates its own copy, persists to the DB
    and pushes the authoritative state back. Nothing the client sends about weight,
    item identity or amounts is trusted.

    Containers per player session:
        - 'player'  : Config.Slots slots, weight-limited (Config.MaxWeight)
        - 'hotbar'  : Config.HotbarSlots slots, weight-limited (shares the cap)
        - 'ground'  : a shared grid near the player; NOT weight-limited (it's the floor)

    Security model (see also the validation helpers below):
        * Player exists check on every net event / callback.
        * Server-side distance check for ground interactions.
        * Per-source cooldown table to rate-limit spam.
        * Numeric inputs clamped to positive integers with max caps.
]]

local QBCore = exports['qb-core']:GetCoreObject()

-- In-memory state keyed by citizenid. Each entry is:
--   inventories[citizenid] = { player = {slot=stack}, hotbar = {...}, ground = {...} }
-- A "stack" is { item = <name>, count = <int>, metadata = <table|nil> }.
local Inventories = {}

-- Reverse lookup: source -> citizenid, rebuilt on load/unload.
local SourceToCid = {}

-- Per-source last-action timestamp for rate limiting (anti-spam).
local LastAction = {}

-- ============================================================================
-- Helpers: registry, sizing, validation
-- ============================================================================

-- Number of slots a given container exposes (also serves as range validation).
local function ContainerSize(container)
    if container == 'player' then return Config.Slots end
    if container == 'hotbar' then return Config.HotbarSlots end
    if container == 'ground' then return Config.GroundSlots end
    return nil -- unknown container
end

-- Containers that count toward the player's personal weight cap.
local function IsWeightLimited(container)
    return container == 'player' or container == 'hotbar'
end

-- True only for registered items; everything else is rejected.
local function ItemDef(name)
    return Config.Items[name]
end

-- Clamp an arbitrary client value to a positive integer within [1, max].
local function SanitizeCount(value, max)
    local n = tonumber(value)
    if not n then return nil end
    n = math.floor(n)
    if n < 1 then return nil end
    if max and n > max then n = max end
    return n
end

-- Rate limiter: returns true if this source is allowed to act right now.
local function PassCooldown(src)
    local now = GetGameTimer()
    local last = LastAction[src]
    if last and (now - last) < Config.ActionCooldown then
        return false
    end
    LastAction[src] = now
    return true
end

-- Total weight (grams) of the two weight-limited containers for a citizen.
-- Weight is ALWAYS derived from the registry, never from the client.
local function ComputeWeight(inv)
    local total = 0
    for _, container in ipairs({ 'player', 'hotbar' }) do
        for _, stack in pairs(inv[container]) do
            local def = ItemDef(stack.item)
            if def then
                total = total + (def.weight * stack.count)
            end
        end
    end
    return total
end

-- ============================================================================
-- State assembly for the NUI
-- ============================================================================

-- Build a plain serializable snapshot the React app understands.
local function BuildState(cid)
    local inv = Inventories[cid]
    if not inv then return nil end

    -- Convert a container's slot map into a slot->payload table the UI renders.
    local function pack(container)
        local out = {}
        local size = ContainerSize(container)
        for slot = 1, size do
            local stack = inv[container][slot]
            if stack then
                local def = ItemDef(stack.item) or {}
                out[tostring(slot)] = {
                    item = stack.item,
                    count = stack.count,
                    label = def.label or stack.item,
                    weight = def.weight or 0,
                    stackable = def.stackable == true,
                    usable = def.usable == true,
                    image = def.image,
                    description = def.description or ''
                }
            end
        end
        return out
    end

    return {
        player = { slots = Config.Slots, items = pack('player') },
        hotbar = { slots = Config.HotbarSlots, items = pack('hotbar') },
        ground = { slots = Config.GroundSlots, items = pack('ground') },
        weight = ComputeWeight(inv),
        maxWeight = Config.MaxWeight
    }
end

-- Push the authoritative state to a single client.
local function SyncState(src)
    local cid = SourceToCid[src]
    if not cid then return end
    local state = BuildState(cid)
    if state then
        TriggerClientEvent('srp_inventory:client:setState', src, state)
    end
end

-- ============================================================================
-- Persistence (oxmysql)
-- ============================================================================

-- Load a citizen's inventory from the DB, seeding the starter loadout once.
local function LoadInventory(cid)
    local inv = { player = {}, hotbar = {}, ground = {} }

    local rows = MySQL.query.await(
        'SELECT container, slot, item, count, metadata FROM player_inventory WHERE citizenid = ?',
        { cid }
    ) or {}

    if #rows == 0 then
        -- First-time player: grant starter items (server-defined only).
        for _, entry in ipairs(Config.StarterItems) do
            if ItemDef(entry.item) and ContainerSize(entry.container) and entry.slot <= ContainerSize(entry.container) then
                inv[entry.container][entry.slot] = { item = entry.item, count = entry.count, metadata = nil }
            end
        end
    else
        for _, row in ipairs(rows) do
            local container = row.container
            local size = ContainerSize(container)
            -- Defensive: ignore rows for unknown containers / out-of-range slots.
            if size and row.slot >= 1 and row.slot <= size and ItemDef(row.item) then
                local metadata = nil
                if row.metadata then
                    local ok, decoded = pcall(json.decode, row.metadata)
                    if ok then
                        metadata = decoded
                    else
                        -- Corrupt JSON in this row: degrade to nil metadata, but do NOT stay silent.
                        print(('[srp_inventory] WARNING: bad metadata JSON for %s slot %s (%s); using nil.')
                            :format(container, tostring(row.slot), tostring(decoded)))
                    end
                end
                inv[container][row.slot] = { item = row.item, count = row.count, metadata = metadata }
            end
        end
    end

    Inventories[cid] = inv
    return inv
end

-- Persist the whole inventory for a citizen. We delete then re-insert because the
-- slot layout changes wholesale on most actions; the table is tiny per player.
local function SaveInventory(cid)
    local inv = Inventories[cid]
    if not inv then return end

    MySQL.query.await('DELETE FROM player_inventory WHERE citizenid = ?', { cid })

    for _, container in ipairs({ 'player', 'hotbar', 'ground' }) do
        for slot, stack in pairs(inv[container]) do
            if stack and stack.count and stack.count > 0 then
                MySQL.insert.await(
                    'INSERT INTO player_inventory (citizenid, container, slot, item, count, metadata) VALUES (?, ?, ?, ?, ?, ?)',
                    {
                        cid,
                        container,
                        slot,
                        stack.item,
                        stack.count,
                        stack.metadata and json.encode(stack.metadata) or nil
                    }
                )
            end
        end
    end
end

-- ============================================================================
-- Distance check for ground interactions
-- ============================================================================

-- Per-citizen anchor coords recorded the first time the ground grid is touched.
-- A drop "places items on the floor where the player stood"; subsequent ground
-- interactions must happen within Config.GroundRadius of that anchor. This is a
-- real server-side distance check that blocks teleport/long-range abuse: a client
-- cannot drag from a ground pile it has walked far away from.
local GroundAnchor = {}

-- Returns true if the player is close enough to interact with the shared ground grid.
-- The first interaction (re)anchors the pile to the player's current position.
local function NearGround(src, cid)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    local coords = GetEntityCoords(ped)
    if not coords then return false end

    local anchor = GroundAnchor[cid]
    if not anchor then
        -- No pile yet: anchor here and allow.
        GroundAnchor[cid] = coords
        return true
    end

    -- Re-anchor (and allow) once the player has wandered off and the pile is empty.
    local inv = Inventories[cid]
    local empty = true
    if inv then
        for _ in pairs(inv.ground) do empty = false break end
    end
    if empty then
        GroundAnchor[cid] = coords
        return true
    end

    return #(coords - anchor) < Config.GroundRadius
end

-- ============================================================================
-- Core mutation: MOVE / SWAP / SPLIT
-- ============================================================================

--[[
    Attempt to move `count` units from (fromContainer, fromSlot) to
    (toContainer, toSlot). Returns true on success.

    Rules enforced:
      - both containers/slots valid and in range
      - source slot actually holds an item
      - count is a positive integer <= available
      - merging only allowed for identical, stackable items
      - non-stackable items occupy a slot alone
      - destination weight-limited container must stay <= Config.MaxWeight
      - ground interactions require proximity
]]
local function TryMove(src, cid, fromContainer, fromSlot, toContainer, toSlot, count)
    local inv = Inventories[cid]
    if not inv then return false end

    local fromSize = ContainerSize(fromContainer)
    local toSize = ContainerSize(toContainer)
    if not fromSize or not toSize then return false end
    if fromSlot < 1 or fromSlot > fromSize then return false end
    if toSlot < 1 or toSlot > toSize then return false end
    -- No-op move onto itself.
    if fromContainer == toContainer and fromSlot == toSlot then return false end

    -- Proximity gate for any move that touches the ground grid.
    if (fromContainer == 'ground' or toContainer == 'ground') and not NearGround(src, cid) then
        return false
    end

    local source = inv[fromContainer][fromSlot]
    if not source then return false end

    local def = ItemDef(source.item)
    if not def then return false end -- corrupt/unknown source; refuse

    -- Clamp the requested amount to what actually exists.
    local moveCount = SanitizeCount(count, source.count)
    if not moveCount then return false end
    if moveCount > source.count then moveCount = source.count end

    local target = inv[toContainer][toSlot]

    -- Helper: weight delta if we add `qty` of `def.weight` units into a limited container.
    local function withinWeight(destContainer, qty)
        if not IsWeightLimited(destContainer) then return true end
        -- Moving within the same weight-limited pool is weight-neutral.
        if IsWeightLimited(fromContainer) and IsWeightLimited(destContainer) then
            return true
        end
        local projected = ComputeWeight(inv) + (def.weight * qty)
        return projected <= Config.MaxWeight
    end

    if not target then
        -- Empty destination: move (or split) into it.
        if not withinWeight(toContainer, moveCount) then return false end

        if moveCount >= source.count then
            -- Whole stack relocates.
            inv[toContainer][toSlot] = { item = source.item, count = source.count, metadata = source.metadata }
            inv[fromContainer][fromSlot] = nil
        else
            -- Split: stackable items only may leave a remainder behind.
            if not def.stackable then return false end
            inv[toContainer][toSlot] = { item = source.item, count = moveCount, metadata = source.metadata }
            source.count = source.count - moveCount
        end
        return true
    end

    -- Destination occupied.
    if target.item == source.item and def.stackable then
        -- Merge identical stackable items.
        if not withinWeight(toContainer, moveCount) then return false end
        target.count = target.count + moveCount
        if moveCount >= source.count then
            inv[fromContainer][fromSlot] = nil
        else
            source.count = source.count - moveCount
        end
        return true
    else
        -- Different items: only a full-stack swap is allowed (no partial onto occupied).
        if moveCount ~= source.count then return false end

        -- Swapping must respect the weight cap when crossing the limited boundary.
        -- Compute the net effect: remove source's contribution from its side, add target's.
        if IsWeightLimited(fromContainer) ~= IsWeightLimited(toContainer) then
            local targetDef = ItemDef(target.item)
            if not targetDef then return false end
            local incoming, outgoing = 0, 0
            -- After swap: source item lands in `toContainer`, target item lands in `fromContainer`.
            if IsWeightLimited(toContainer) then incoming = incoming + def.weight * source.count end
            if IsWeightLimited(fromContainer) then incoming = incoming + targetDef.weight * target.count end
            if IsWeightLimited(fromContainer) then outgoing = outgoing + def.weight * source.count end
            if IsWeightLimited(toContainer) then outgoing = outgoing + targetDef.weight * target.count end
            local projected = ComputeWeight(inv) - outgoing + incoming
            if projected > Config.MaxWeight then return false end
        end

        inv[fromContainer][fromSlot] = target
        inv[toContainer][toSlot] = source
        return true
    end
end

-- ============================================================================
-- Net events: every handler re-validates Player + cooldown
-- ============================================================================

-- Resolve and validate the calling player for any handler.
local function ResolveCaller(src)
    if not PassCooldown(src) then return nil end
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return nil end
    local cid = Player.PlayerData.citizenid
    if not cid or not Inventories[cid] then return nil end
    return cid
end

-- MOVE / SWAP / SPLIT intent.
RegisterNetEvent('srp_inventory:server:move', function(payload)
    local src = source
    local cid = ResolveCaller(src)
    if not cid then return end
    if type(payload) ~= 'table' then SyncState(src) return end

    local fromContainer = payload.fromContainer
    local toContainer = payload.toContainer
    local fromSlot = tonumber(payload.fromSlot)
    local toSlot = tonumber(payload.toSlot)
    local count = payload.count

    if not fromSlot or not toSlot then SyncState(src) return end
    fromSlot = math.floor(fromSlot)
    toSlot = math.floor(toSlot)

    -- Mutate then persist+sync regardless (rejected moves simply re-sync unchanged).
    local changed = TryMove(src, cid, fromContainer, fromSlot, toContainer, toSlot, count)
    if changed then
        SaveInventory(cid)
    end
    SyncState(src)
end)

-- Shared "use" implementation. Kept as a plain function (not an event) so callers
-- pass an explicit src/cid; relying on `source` across TriggerEvent is unreliable.
local function DoUseItem(src, cid, container, slot)
    local inv = Inventories[cid]
    if not inv then SyncState(src) return end

    local size = ContainerSize(container)
    if not size or slot < 1 or slot > size then SyncState(src) return end

    local stack = inv[container][slot]
    if not stack then SyncState(src) return end

    local def = ItemDef(stack.item)
    if not def or not def.usable then SyncState(src) return end

    -- Fire a server-side usable hook other resources can listen to (e.g. health on bandage).
    -- Doing the "effect" here keeps reward/consumption logic on the server.
    TriggerEvent('srp_inventory:server:itemUsed', src, stack.item, stack.metadata)

    -- Consume one unit of consumables. Non-consumable "tools" (phone/radio/repairkit)
    -- are merely triggered and stay in the inventory.
    local consumable = (stack.item == 'water' or stack.item == 'bread'
        or stack.item == 'bandage' or stack.item == 'lockpick')
    if consumable then
        stack.count = stack.count - 1
        if stack.count <= 0 then
            inv[container][slot] = nil
        end
        SaveInventory(cid)
    end

    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Inventory',
        description = ('You used %s.'):format(def.label),
        type = 'inform'
    })

    SyncState(src)
end

-- USE intent: consume/trigger a usable item from a given slot.
RegisterNetEvent('srp_inventory:server:use', function(payload)
    local src = source
    local cid = ResolveCaller(src)
    if not cid then return end
    if type(payload) ~= 'table' then SyncState(src) return end

    local container = payload.container
    local slot = tonumber(payload.slot)
    if not container or not slot then SyncState(src) return end
    slot = math.floor(slot)

    DoUseItem(src, cid, container, slot)
end)

-- DROP intent: move `count` units from a player/hotbar slot onto the shared ground grid.
RegisterNetEvent('srp_inventory:server:drop', function(payload)
    local src = source
    local cid = ResolveCaller(src)
    if not cid then return end
    if type(payload) ~= 'table' then SyncState(src) return end

    local container = payload.container
    local slot = tonumber(payload.slot)
    local count = payload.count
    if not container or not slot then SyncState(src) return end
    slot = math.floor(slot)

    -- You can only drop from things you carry.
    if container ~= 'player' and container ~= 'hotbar' then SyncState(src) return end

    local inv = Inventories[cid]
    local size = ContainerSize(container)
    if slot < 1 or slot > size then SyncState(src) return end

    local stack = inv[container][slot]
    if not stack then SyncState(src) return end

    local dropCount = SanitizeCount(count, stack.count)
    if not dropCount then SyncState(src) return end
    if dropCount > stack.count then dropCount = stack.count end

    -- Anchor the ground pile to where the player is standing right now. The proximity
    -- gate in NearGround() then prevents dragging from this pile after walking away.
    local dropPed = GetPlayerPed(src)
    if dropPed and dropPed ~= 0 then
        GroundAnchor[cid] = GetEntityCoords(dropPed)
    end

    -- Find the first free ground slot (ground is unlimited weight but limited slots).
    local groundSlot = nil
    -- First, try to merge into an existing identical stackable ground stack.
    local def = ItemDef(stack.item)
    if def and def.stackable then
        for gSlot = 1, Config.GroundSlots do
            local g = inv.ground[gSlot]
            if g and g.item == stack.item then
                groundSlot = gSlot
                break
            end
        end
    end
    if not groundSlot then
        for gSlot = 1, Config.GroundSlots do
            if not inv.ground[gSlot] then
                groundSlot = gSlot
                break
            end
        end
    end
    if not groundSlot then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Inventory', description = 'The ground is full here.', type = 'error'
        })
        SyncState(src)
        return
    end

    local existing = inv.ground[groundSlot]
    if existing and existing.item == stack.item and def and def.stackable then
        existing.count = existing.count + dropCount
    else
        inv.ground[groundSlot] = { item = stack.item, count = dropCount, metadata = stack.metadata }
    end

    stack.count = stack.count - dropCount
    if stack.count <= 0 then
        inv[container][slot] = nil
    end

    SaveInventory(cid)
    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Inventory',
        description = ('Dropped %dx %s.'):format(dropCount, def and def.label or stack.item),
        type = 'success'
    })
    SyncState(src)
end)

-- GIVE intent: hand `count` units from a slot to the closest player.
RegisterNetEvent('srp_inventory:server:give', function(payload)
    local src = source
    local cid = ResolveCaller(src)
    if not cid then return end
    if type(payload) ~= 'table' then SyncState(src) return end

    local container = payload.container
    local slot = tonumber(payload.slot)
    local count = payload.count
    if not container or not slot then SyncState(src) return end
    slot = math.floor(slot)

    if container ~= 'player' and container ~= 'hotbar' then SyncState(src) return end

    local giverInv = Inventories[cid]
    local size = ContainerSize(container)
    if slot < 1 or slot > size then SyncState(src) return end

    local stack = giverInv[container][slot]
    if not stack then SyncState(src) return end

    local giveCount = SanitizeCount(count, stack.count)
    if not giveCount then SyncState(src) return end
    if giveCount > stack.count then giveCount = stack.count end

    -- Find the nearest OTHER player within 3.0m (server-side distance check).
    local giverPed = GetPlayerPed(src)
    if not giverPed or giverPed == 0 then SyncState(src) return end
    local giverCoords = GetEntityCoords(giverPed)

    local targetSrc, bestDist = nil, 3.0
    for _, pid in ipairs(GetPlayers()) do
        pid = tonumber(pid)
        if pid and pid ~= src then
            local pPed = GetPlayerPed(pid)
            if pPed and pPed ~= 0 then
                local dist = #(giverCoords - GetEntityCoords(pPed))
                if dist < bestDist then
                    bestDist = dist
                    targetSrc = pid
                end
            end
        end
    end

    if not targetSrc then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Inventory', description = 'No one nearby to give to.', type = 'error'
        })
        SyncState(src)
        return
    end

    local targetCid = SourceToCid[targetSrc]
    local targetInv = targetCid and Inventories[targetCid]
    if not targetInv then SyncState(src) return end

    local def = ItemDef(stack.item)
    if not def then SyncState(src) return end

    -- Receiver must have room under their weight cap.
    local projected = ComputeWeight(targetInv) + (def.weight * giveCount)
    if projected > Config.MaxWeight then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Inventory', description = 'They can\'t carry that much.', type = 'error'
        })
        SyncState(src)
        return
    end

    -- Place into receiver: merge if stackable, else first free player slot.
    local placed = false
    if def.stackable then
        for s = 1, Config.Slots do
            local t = targetInv.player[s]
            if t and t.item == stack.item then
                t.count = t.count + giveCount
                placed = true
                break
            end
        end
    end
    if not placed then
        for s = 1, Config.Slots do
            if not targetInv.player[s] then
                targetInv.player[s] = { item = stack.item, count = giveCount, metadata = stack.metadata }
                placed = true
                break
            end
        end
    end
    if not placed then
        TriggerClientEvent('ox_lib:notify', src, {
            title = 'Inventory', description = 'Their inventory is full.', type = 'error'
        })
        SyncState(src)
        return
    end

    -- Deduct from giver.
    stack.count = stack.count - giveCount
    if stack.count <= 0 then
        giverInv[container][slot] = nil
    end

    if targetCid then SaveInventory(targetCid) end
    SaveInventory(cid)

    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Inventory',
        description = ('Gave %dx %s.'):format(giveCount, def.label),
        type = 'success'
    })
    TriggerClientEvent('ox_lib:notify', targetSrc, {
        title = 'Inventory',
        description = ('Received %dx %s.'):format(giveCount, def.label),
        type = 'success'
    })

    SyncState(targetSrc)
    SyncState(src)
end)

-- USE-HOTBAR intent: trigger the item in hotbar slot index (1..HotbarSlots).
RegisterNetEvent('srp_inventory:server:useHotbar', function(payload)
    local src = source
    local cid = ResolveCaller(src)
    if not cid then return end
    if type(payload) ~= 'table' then return end

    local index = tonumber(payload.index)
    if not index then return end
    index = math.floor(index)
    if index < 1 or index > Config.HotbarSlots then return end

    -- Reuse the shared use logic with an explicit src/cid (no source propagation).
    DoUseItem(src, cid, 'hotbar', index)
end)

-- ============================================================================
-- Callback: client requests the full authoritative state on open
-- ============================================================================

lib.callback.register('srp_inventory:getState', function(source)
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return nil end
    local cid = Player.PlayerData.citizenid
    if not cid then return nil end

    -- Lazy-load if the player loaded before this resource finished starting.
    if not Inventories[cid] then
        LoadInventory(cid)
    end
    SourceToCid[src] = cid

    return BuildState(cid)
end)

-- ============================================================================
-- Lifecycle: load on player set, save on unload/disconnect/stop
-- ============================================================================

RegisterNetEvent('QBCore:Server:OnPlayerLoaded', function()
    local src = source
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then return end
    local cid = Player.PlayerData.citizenid
    if not cid then return end
    SourceToCid[src] = cid
    LoadInventory(cid)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    local cid = SourceToCid[src]
    if cid then
        SaveInventory(cid)
    end
    SourceToCid[src] = nil
    LastAction[src] = nil
end)

AddEventHandler('playerDropped', function()
    local src = source
    local cid = SourceToCid[src]
    if cid then
        SaveInventory(cid)
        -- Drop the in-memory copy so a reconnect reloads cleanly from the DB.
        Inventories[cid] = nil
        GroundAnchor[cid] = nil
    end
    SourceToCid[src] = nil
    LastAction[src] = nil
end)

-- On resource stop, flush every loaded inventory so nothing is lost on restart.
AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for cid in pairs(Inventories) do
        SaveInventory(cid)
    end
end)

-- On resource start, load already-connected players (covers a live restart).
AddEventHandler('onResourceStart', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, pid in ipairs(GetPlayers()) do
        local Player = QBCore.Functions.GetPlayer(tonumber(pid))
        if Player then
            local cid = Player.PlayerData.citizenid
            if cid then
                SourceToCid[tonumber(pid)] = cid
                LoadInventory(cid)
            end
        end
    end
end)

-- ============================================================================
-- Optional export so other resources can grant items the SERVER-AUTHORITATIVE way.
-- ============================================================================

-- Grant `count` of `item` to a player by source. Returns true on success.
-- Always validates against the registry and weight cap; never trusts external weight.
exports('AddItem', function(src, item, count, container, metadata)
    local cid = SourceToCid[src]
    if not cid or not Inventories[cid] then return false end
    local def = ItemDef(item)
    if not def then return false end

    count = SanitizeCount(count, 10000)
    if not count then return false end

    container = container or 'player'
    if container ~= 'player' and container ~= 'hotbar' then return false end

    local inv = Inventories[cid]
    local projected = ComputeWeight(inv) + (def.weight * count)
    if projected > Config.MaxWeight then return false end

    local placed = false
    if def.stackable then
        for s = 1, ContainerSize(container) do
            local t = inv[container][s]
            if t and t.item == item then
                t.count = t.count + count
                placed = true
                break
            end
        end
    end
    if not placed then
        for s = 1, ContainerSize(container) do
            if not inv[container][s] then
                inv[container][s] = { item = item, count = count, metadata = metadata }
                placed = true
                break
            end
        end
    end
    if not placed then return false end

    SaveInventory(cid)
    SyncState(src)
    return true
end)
