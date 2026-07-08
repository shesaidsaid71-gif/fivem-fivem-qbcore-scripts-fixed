--[[
    srp_delivery - config.lua
    Central tuning file for the delivery job.
    NOTE: economy values (BasePay, PayPerLevel, MaxPay, XP) are read ONLY by the server.
    The client never decides money or XP; it merely renders blips/markers/progress.
]]

Config = {}

-- The job NPC the player interacts with to start/end a shift (ox_target on this ped).
Config.Ped = {
    model = `s_m_m_postal_01`,          -- backtick = compile-time hash of the model name
    coords = vector4(-424.21, -2790.45, 6.0, 45.0) -- x, y, z, heading
}

-- All possible delivery stops. A route is a shuffled subset of these (size = StopsPerRoute).
-- vector4 = drop-off coords + heading used for the blip/marker.
Config.Locations = {
    vector4(-571.23, -2728.41, 6.0, 0.0),
    vector4(-340.12, -2541.88, 6.0, 90.0),
    vector4(-72.55, -2519.66, 6.0, 180.0),
    vector4(150.88, -2300.12, 6.0, 270.0),
    vector4(425.66, -2080.44, 6.0, 45.0),
    vector4(812.33, -1715.21, 28.0, 135.0),
    vector4(1133.55, -1521.88, 35.0, 200.0),
    vector4(-1037.66, -2733.55, 20.0, 330.0),
    vector4(-1192.44, -1521.33, 4.0, 120.0),
    vector4(-628.11, -1240.55, 10.0, 60.0),
    vector4(-247.88, -1469.22, 31.0, 210.0),
    vector4(120.44, -1041.66, 29.0, 75.0)
}

-- How many stops make up a single route/run.
Config.StopsPerRoute = 5

-- Server-side distance gate: the player's ped must be within this many units of the
-- stop coords for a delivery to count. Blocks teleport / coordinate spoofing.
Config.StopRadius = 8.0

-- Economy (server-authoritative).
Config.BasePay = 150          -- base cash per delivered stop at level 1
Config.PayPerLevel = 0.10     -- +10% of BasePay per level above 1
Config.MaxPay = 600           -- hard cap on per-stop payout
Config.EndBonus = 500         -- bonus paid in bank when the whole route is finished

-- Progression.
Config.XpPerStop = 10         -- XP gained per successful delivery
Config.XpPerLevel = 100       -- threshold multiplier: need (level * XpPerLevel) to level up
Config.MaxLevel = 20          -- level cap

-- Anti-spam: minimum seconds that must pass between two deliveries by the same player.
Config.MinSecondsBetweenStops = 5
