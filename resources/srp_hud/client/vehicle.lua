-- srp_hud :: client/vehicle.lua
-- Vehicle HUD + seatbelt system.
-- Shows: speed (km/h or mph), fuel, current gear, seatbelt on/off, engine health.
-- Seatbelt:
--   * RegisterKeyMapping(Config.SeatbeltKey) toggles the belt while driving.
--   * Belt OFF  -> ped CAN fly through the windscreen on hard crashes (realism).
--   * Belt ON   -> ped is locked in (no ejection).
--
-- NUI MESSAGE PROTOCOL (see html/script.js):
--   { action = 'vehicle', payload = { speed=, fuel=, gear=, belt=true|false, engine= } }
--     -> nil fields are left unchanged on the JS side.
--   { action = 'vehicleVisible', value = true|false }
--     -> show/hide the whole vehicle cluster (hidden when on foot to save draw work).

local seatbeltOn   = false   -- current belt state (resets to false on entering a vehicle)
local inVehicle    = false   -- are we currently the DRIVER/occupant of a car?
local lastVeh      = nil      -- last vehicle handle we processed
local lastSentVeh  = {}       -- diff cache for the vehicle payload

-- Conversion factor: GetEntitySpeed returns m/s. * 3.6 = km/h, * 2.236936 = mph.
local SPEED_FACTOR = Config.UseMph and 2.236936 or 3.6

-- Helpers ---------------------------------------------------------------------

-- Cache math.floor: iround runs several times per vehicle tick (Wait(100)) on a
-- hot path, so avoid the repeated global-table lookup.
local floor = math.floor

-- Round to an integer for stable diffing (speed/fuel/engine don't need decimals).
local function iround(v)
    return floor(v + 0.5)
end

-- Apply the physical effect of the current belt state to the ped.
-- Config flag 32 (PED_FLAG_CAN_FLY_THROUGH_WINDSCREEN): when belt is OFF we set it
-- to false meaning "do NOT block ejection" -> ped can fly out. We also tune the
-- windscreen ejection physics so it only triggers on genuinely hard impacts.
local function applyBeltPhysics(ped, beltState)
    if beltState then
        -- Belt ON: lock the ped in. true = prevent flying through windscreen.
        SetPedConfigFlag(ped, 32, true)
    else
        -- Belt OFF: allow ejection on hard crashes.
        SetPedConfigFlag(ped, 32, false)
        -- (minSpeed, damageThreshold, ...) tuned so only big hits eject the ped.
        SetFlyThroughWindscreenParams(17.0, 2.0, 200.0, 0.0)
    end
end

-- Send a vehicle field only if it changed since the last frame.
local function buildVehDiff(current)
    local diff = nil
    for key, val in pairs(current) do
        if lastSentVeh[key] ~= val then
            diff = diff or {}
            diff[key] = val
            lastSentVeh[key] = val
        end
    end
    return diff
end

-- Read fuel for a vehicle.
-- NOTE: this uses the built-in native GetVehicleFuelLevel.
-- If you run LegacyFuel or ox_fuel, swap the single line below for:
--   return exports['LegacyFuel']:GetFuel(veh)      -- LegacyFuel
--   return exports['ox_fuel']:GetFuel(veh)         -- (or read the statebag) for ox_fuel
local function getFuel(veh)
    return GetVehicleFuelLevel(veh)
end

-- Resolve a human-friendly gear label. Gear 0 while moving forward reads as "R"/"N";
-- we show "R" when reversing, otherwise the raw gear number (or "N" at standstill).
local function getGearLabel(veh)
    local gear = GetVehicleCurrentGear(veh)
    local speed = GetEntitySpeedVector(veh, true).y -- forward/back component
    if speed < -1.0 then
        return "R"
    elseif gear == 0 then
        return "N"
    end
    return tostring(gear)
end

-- Seatbelt toggle (command + keymapping) --------------------------------------

-- The command does the actual toggle. RegisterKeyMapping binds Config.SeatbeltKey
-- to it and lets players rebind under Settings > Key Bindings.
RegisterCommand('srp_toggle_seatbelt', function()
    -- Guard: only meaningful when we are actually inside a vehicle.
    local ped = PlayerPedId()
    if not IsPedInAnyVehicle(ped, false) then return end

    seatbeltOn = not seatbeltOn
    applyBeltPhysics(ped, seatbeltOn)

    -- Belt sound feedback (subtle click-style beep using GTA frontend sounds).
    if seatbeltOn then
        PlaySoundFrontend(-1, "PIN_GOOD", "ATM_SOUNDS", true)
        lib.notify({ title = 'Seatbelt', description = 'Belt fastened', type = 'success' })
    else
        PlaySoundFrontend(-1, "PIN_BAD", "ATM_SOUNDS", true)
        lib.notify({ title = 'Seatbelt', description = 'Belt unfastened', type = 'inform' })
    end

    -- Push the new belt state to the NUI immediately (don't wait for the loop).
    SendNUIMessage({ action = 'vehicle', payload = { belt = seatbeltOn } })
    lastSentVeh.belt = seatbeltOn
end, false)

RegisterKeyMapping('srp_toggle_seatbelt', 'Toggle Seatbelt', 'keyboard', Config.SeatbeltKey)

-- Vehicle loop ----------------------------------------------------------------

CreateThread(function()
    -- Respect the master switch: if vehicle HUD is disabled, never run the loop.
    if not Config.ShowVehicleHud then
        SendNUIMessage({ action = 'vehicleVisible', value = false })
        return
    end

    while true do
        local ped = PlayerPedId()
        local veh = GetVehiclePedIsIn(ped, false)
        local wait = 500 -- on foot: cheap idle polling

        if veh ~= 0 and IsPedInAnyVehicle(ped, false) then
            wait = 100 -- in a vehicle: faster, smoother updates

            -- Entering a new vehicle: reset belt to OFF and reveal the cluster.
            if not inVehicle or veh ~= lastVeh then
                inVehicle  = true
                lastVeh    = veh
                seatbeltOn = false
                applyBeltPhysics(ped, false)
                lastSentVeh = {} -- force a full repaint for the new vehicle
                SendNUIMessage({ action = 'vehicleVisible', value = true })
            end

            -- Sample live vehicle values.
            local speed  = iround(GetEntitySpeed(veh) * SPEED_FACTOR)
            local fuel   = iround(getFuel(veh))
            -- Engine health native ranges roughly -4000..1000; clamp to a 0..100 bar.
            local engine = GetVehicleEngineHealth(veh)
            engine = iround(((engine < 0 and 0 or engine) / 1000.0) * 100.0)
            if engine > 100 then engine = 100 end

            local current = {
                speed  = speed,
                fuel   = (fuel < 0 and 0 or (fuel > 100 and 100 or fuel)),
                gear   = getGearLabel(veh),
                belt   = seatbeltOn,
                engine = engine,
            }

            local diff = buildVehDiff(current)
            if diff then
                SendNUIMessage({ action = 'vehicle', payload = diff })
            end
        else
            -- Left the vehicle: hide the cluster and clear belt physics once.
            if inVehicle then
                inVehicle  = false
                lastVeh    = nil
                seatbeltOn = false
                -- Restore "locked in" default so the on-foot ped isn't flagged.
                SetPedConfigFlag(ped, 32, true)
                lastSentVeh = {}
                SendNUIMessage({ action = 'vehicleVisible', value = false })
            end
        end

        Wait(wait)
    end
end)

-- Safety: if the seatbelt is OFF and the player bails / crashes hard, GTA handles
-- the ejection via the config flag we set. We additionally keep the belt honest by
-- re-asserting physics each time the ped changes vehicles (handled in the loop above).
