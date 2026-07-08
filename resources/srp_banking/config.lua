--[[
    srp_banking - config
    Central configuration for ATM props, bank locations and transaction limits.
    These values are read by BOTH client (to build target zones) and server (to clamp amounts).
    The server NEVER trusts client-supplied limits; it always re-reads these caps itself.
]]

Config = {}

-- Prop models that count as an ATM. ox_target attaches a "Use ATM" option to every entity
-- whose model matches one of these hashes. Names are hashed at runtime on the client.
Config.AtmProps = {
    'prop_atm_01',
    'prop_atm_02',
    'prop_atm_03',
    'prop_fleeca_atm',
}

-- Physical bank buildings. Each entry gets a sphere target zone with an "Open bank" option.
-- coords = where the interaction point is, label = shown in the NUI header.
Config.BankLocations = {
    { coords = vector3(149.93, -1042.05, 29.37),  label = 'Fleeca Bank - Legion Square' },
    { coords = vector3(-1212.98, -330.84, 37.78), label = 'Fleeca Bank - Rockford Hills' },
    { coords = vector3(-2962.6, 482.6, 15.7),     label = 'Fleeca Bank - Great Ocean Hwy' },
    { coords = vector3(1175.06, 2706.65, 38.09),  label = 'Fleeca Bank - Route 68' },
    { coords = vector3(-351.53, -49.52, 49.04),   label = 'Fleeca Bank - Vinewood' },
    { coords = vector3(241.97, 220.7, 106.28),    label = 'Pacific Standard Bank' },
}

-- Radius (metres) the server uses to verify the player is actually near an ATM or bank
-- before allowing any money operation. Generous enough for prop bounds, tight enough to block teleporting.
Config.UseDistance = 3.5

-- Hard ceiling for a single deposit/withdraw. The server clamps to this regardless of UI input.
Config.MaxTransaction = 1000000

-- Hard ceiling for a single transfer between players.
Config.MaxTransfer = 500000

-- Master switch for player-to-player transfers. When false the server rejects every transfer.
Config.AllowTransfer = true

-- Minimum milliseconds between two money operations from the same source.
-- Prevents a tampered NUI from hammering the database with rapid requests.
Config.RateLimitMs = 600
