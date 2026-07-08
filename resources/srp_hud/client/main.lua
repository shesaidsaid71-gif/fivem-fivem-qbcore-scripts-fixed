-- srp_hud :: client/main.lua
-- Player STATUS HUD: health, armor, hunger, thirst, stress, stamina, oxygen.
-- Responsibilities:
--   * keep a local mirror of hunger/thirst/stress (pushed by qb-core / qb-smallresources),
--   * sample native player stats on a slow loop (Config.UpdateMs),
--   * push ONLY changed values to the NUI to keep resmon near-zero.
--
-- NUI MESSAGE PROTOCOL (see html/script.js):
--   { action = 'status', payload = { health=, armor=, hunger=, thirst=,
--                                    stress=, stamina=, oxygen= } }
--     -> any field that is `nil` means "leave unchanged / hide" on the JS side.
--   { action = 'hudVisible', value = true|false }
--     -> master show/hide for the whole HUD root.

local QBCore = exports['qb-core']:GetCoreObject()

-- Locally mirrored "needs". These are driven by server events, NOT by us guessing.
-- We keep them here so the status loop can paint them every tick without re-querying.
local needs = { hunger = 100.0, thirst = 100.0, stress = 0.0 }

-- Whether the player is fully loaded in. We never paint the HUD before that.
local isLoggedIn = false

-- Cache of the last payload we sent to the NUI. We diff against this so an
-- unchanged value never triggers a SendNUIMessage (the #1 resmon win here).
local lastSent = {}

-- Small helpers ---------------------------------------------------------------

-- Cache math.floor: clampRound runs several times per status tick on the
-- hottest path, so avoid the repeated global-table lookup.
local floor = math.floor

-- Clamp a number into [min,max] and round to 1 decimal for stable diffing.
-- Rounding avoids spamming the NUI with imperceptible floating-point jitter.
local function clampRound(value, min, max)
    if value < min then value = min elseif value > max then value = max end
    return floor(value * 10 + 0.5) / 10
end

-- Send a status field only if it actually changed since the last frame.
-- Returns the (possibly trimmed) diff table to hand to SendNUIMessage.
local function buildDiff(current)
    local diff = nil
    for key, val in pairs(current) do
        if lastSent[key] ~= val then
            diff = diff or {}
            diff[key] = val
            lastSent[key] = val
        end
    end
    return diff
end

-- Initialise the local needs mirror from player metadata on (re)spawn/login.
local function primeNeeds()
    local data = QBCore.Functions.GetPlayerData()
    if data and data.metadata then
        needs.hunger = data.metadata.hunger or 100.0
        needs.thirst = data.metadata.thirst or 100.0
        needs.stress = data.metadata.stress or 0.0
    end
end

-- Event wiring ----------------------------------------------------------------

-- qb-core fires this whenever hunger/thirst change (eating, drinking, decay).
-- We trust these values because they come from the core/server, not arbitrary clients.
RegisterNetEvent('hud:client:UpdateNeeds', function(hunger, thirst)
    if hunger ~= nil then needs.hunger = hunger + 0.0 end
    if thirst ~= nil then needs.thirst = thirst + 0.0 end
end)

-- Stress is pushed by qb-smallresources / qb-ambulancejob style resources.
RegisterNetEvent('hud:client:UpdateStress', function(stress)
    if stress ~= nil then needs.stress = stress + 0.0 end
end)

-- Standard QBCore lifecycle events keep isLoggedIn and the needs mirror correct.
RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function()
    isLoggedIn = true
    primeNeeds()
    SendNUIMessage({ action = 'hudVisible', value = true })
end)

RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    isLoggedIn = false
    lastSent = {} -- force a full repaint on next login
    SendNUIMessage({ action = 'hudVisible', value = false })
end)

-- Some resources re-broadcast the whole player object; refresh our mirror from it.
RegisterNetEvent('QBCore:Player:SetPlayerData', function(data)
    if data and data.metadata then
        needs.hunger = data.metadata.hunger or needs.hunger
        needs.thirst = data.metadata.thirst or needs.thirst
        needs.stress = data.metadata.stress or needs.stress
    end
end)

-- Main status loop ------------------------------------------------------------

CreateThread(function()
    -- Tell the NUI which speed unit label to display (Lua already converts speed).
    SendNUIMessage({ action = 'config', useMph = Config.UseMph })

    -- If the script restarts while the player is already in-game, recover state.
    if LocalPlayer.state.isLoggedIn then
        isLoggedIn = true
        primeNeeds()
        SendNUIMessage({ action = 'hudVisible', value = true })
    end

    -- PlayerId() is the local player slot index; it never changes during a
    -- session, so hoist it out of the hot loop. The ped DOES change (death/
    -- respawn) so it stays re-fetched inside the loop.
    local playerId = PlayerId()

    while true do
        local wait = Config.UpdateMs

        if isLoggedIn then
            local ped = PlayerPedId()

            -- Health native returns 100..200; remap to a clean 0..100 bar.
            local rawHp = GetEntityHealth(ped)
            local health = clampRound(rawHp - 100, 0, 100)
            local armor  = clampRound(GetPedArmour(ped), 0, 100)

            -- Stamina: native returns REMAINING sprint stamina; invert so the bar
            -- represents "how tired you are" filling up as you run out of breath.
            local stamina = nil
            if Config.ShowStamina then
                stamina = clampRound(100.0 - GetPlayerSprintStaminaRemaining(playerId), 0, 100)
            end

            -- Oxygen only matters underwater; otherwise we pass nil so JS hides it.
            local oxygen = nil
            if Config.ShowOxygen and IsPedSwimmingUnderWater(ped) then
                local maxTime = GetPlayerMaxUnderwaterTime and GetPlayerMaxUnderwaterTime(playerId) or 0
                local remain  = GetPlayerUnderwaterTimeRemaining(playerId)
                if maxTime and maxTime > 0 then
                    oxygen = clampRound((remain / maxTime) * 100.0, 0, 100)
                else
                    -- Fallback: GTA's default underwater time is ~10s.
                    oxygen = clampRound((remain / 10.0) * 100.0, 0, 100)
                end
            end

            -- Assemble the current snapshot. Disabled elements are nil -> hidden.
            local current = {
                health = health,
                armor  = armor,
                hunger = clampRound(needs.hunger, 0, 100),
                thirst = clampRound(needs.thirst, 0, 100),
                stress = Config.ShowStress and clampRound(needs.stress, 0, 100) or nil,
                stamina = stamina,
                oxygen = oxygen,
            }

            -- Only message the NUI when something actually moved.
            local diff = buildDiff(current)
            if diff then
                SendNUIMessage({ action = 'status', payload = diff })
            end
        else
            -- Not logged in: idle slowly, nothing to paint.
            wait = 1000
        end

        Wait(wait)
    end
end)
