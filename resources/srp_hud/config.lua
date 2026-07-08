-- srp_hud :: config.lua
-- Single source of truth for HUD behaviour. Tune everything here.
-- This file is loaded as a shared_script so Config is available client-side.

Config = {}

-- Speed unit. false = km/h (default), true = mph.
Config.UseMph = false

-- How often (ms) the player STATUS loop refreshes (health/armor/hunger/etc.).
-- Higher = lower resmon. 250ms is smooth enough for a status HUD while staying cheap.
Config.UpdateMs = 250

-- Toggle individual status elements. Hidden elements are simply never sent to the NUI.
Config.ShowStress  = true
Config.ShowStamina = true
Config.ShowOxygen  = true   -- only ever visible while underwater

-- Master switch for the vehicle cluster (speed/fuel/gear/seatbelt/engine).
Config.ShowVehicleHud = true

-- Key used to toggle the seatbelt. Must be a valid FiveM key name (rawKeyboard).
-- Registered via RegisterKeyMapping so players can rebind it in Settings > Key Bindings.
Config.SeatbeltKey = "B"
