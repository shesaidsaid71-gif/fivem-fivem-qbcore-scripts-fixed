-- srp_robbery / config.lua
-- Central configuration. Loaded as a shared script so both client and server read the same values.
-- IMPORTANT: every gameplay value the server cares about (rewards, cooldowns, cop gate, range)
-- lives here and is enforced SERVER-SIDE. The client only uses Stores/RobberyDuration for UX.

Config = {}

-- Minimum number of ON-DUTY police officers required online before a robbery may start.
-- Counted server-side across all players; the client never decides this.
Config.MinCopsOnline = 2

-- Reward bounds (cash). The actual payout is randomised + clamped on the SERVER between these.
Config.RewardMin = 800
Config.RewardMax = 2500

-- How long the robbery progress bar runs on the client (milliseconds).
Config.RobberyDuration = 20000

-- Per-store cooldown after a successful robbery (seconds). That specific store cannot be robbed again
-- until this elapses.
Config.StoreCooldown = 600

-- Global cooldown across ALL stores (seconds). Prevents one player from chaining robberies
-- back-to-back at different stores. Applied when any robbery starts.
Config.GlobalCooldown = 180

-- Server-side range (metres) used for BOTH the tryStart and complete distance checks.
-- Anti-teleport / anti-spoof: the player must physically be at the register.
Config.RobberyRange = 3.0

-- The list of robbable store registers.
--  name       : human-readable store name (used in dispatch + logs)
--  coords     : vector3 of the register (blip + distance checks use this)
--  zoneSize   : optional ox_target box size; defaults applied client-side if omitted
--  heading    : optional heading for the target box rotation
Config.Stores = {
    {
        name = '24/7 Supermarket (Route 68)',
        coords = vector3(24.47, -1347.30, 29.50),
        zoneSize = vector3(1.6, 1.6, 2.0),
        heading = 270.0,
    },
    {
        name = '24/7 Supermarket (Sandy Shores)',
        coords = vector3(1961.18, 3740.59, 32.34),
        zoneSize = vector3(1.6, 1.6, 2.0),
        heading = 300.0,
    },
    {
        name = 'Rob\'s Liquor (Mirror Park)',
        coords = vector3(1135.81, -982.34, 46.42),
        zoneSize = vector3(1.6, 1.6, 2.0),
        heading = 280.0,
    },
    {
        name = 'LTD Gasoline (Grove Street)',
        coords = vector3(-47.41, -1757.51, 29.42),
        zoneSize = vector3(1.6, 1.6, 2.0),
        heading = 50.0,
    },
    {
        name = 'LTD Gasoline (Mirror Park)',
        coords = vector3(1163.32, -323.74, 69.21),
        zoneSize = vector3(1.6, 1.6, 2.0),
        heading = 100.0,
    },
}
