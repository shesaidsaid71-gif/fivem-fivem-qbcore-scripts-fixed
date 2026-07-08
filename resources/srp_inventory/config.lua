--[[
    srp_inventory - config.lua (shared)
    Central configuration: container sizes, weight cap, the item registry and tunables.
    Loaded on client AND server. The server treats this file as the single source of
    truth for item weight/stackability so the client can NEVER inflate values.
]]

Config = {}

-- Keybind used by RegisterKeyMapping to toggle the inventory (player can rebind in-game).
Config.OpenKey = 'I'

-- Container capacities (number of slots). Used for index validation server-side.
Config.Slots = 30        -- main player grid
Config.HotbarSlots = 5   -- quick-use hotbar
Config.GroundSlots = 30  -- shared "ground" grid near the player (drop/pick-up target)

-- Maximum carry weight in grams for the player container. The server clamps to this.
Config.MaxWeight = 120000 -- 120 kg

-- Distance (in meters) a player must be within to interact with the shared ground grid.
Config.GroundRadius = 5.0

-- Anti-spam: minimum milliseconds between accepted actions from a single source.
Config.ActionCooldown = 120

--[[
    Item registry. The SERVER reads weight/stackable/usable from here and ignores any
    client-claimed values. `image` is a filename the NUI maps to an emoji/placeholder
    (this resource ships no image assets, so the UI degrades gracefully).
        weight    = grams per single unit
        stackable = may share a slot with identical items
        usable    = may be consumed/triggered via Use
]]
Config.Items = {
    water = {
        label = 'Water Bottle',
        weight = 500,
        stackable = true,
        usable = true,
        image = 'water.png',
        description = 'A refreshing bottle of water. Restores a bit of thirst.'
    },
    bread = {
        label = 'Bread',
        weight = 300,
        stackable = true,
        usable = true,
        image = 'bread.png',
        description = 'A loaf of bread. Restores a bit of hunger.'
    },
    phone = {
        label = 'Phone',
        weight = 1000,
        stackable = false,
        usable = true,
        image = 'phone.png',
        description = 'A smartphone. Stay connected on the streets.'
    },
    lockpick = {
        label = 'Lockpick',
        weight = 200,
        stackable = true,
        usable = true,
        image = 'lockpick.png',
        description = 'A flimsy lockpick. Might break on use.'
    },
    bandage = {
        label = 'Bandage',
        weight = 100,
        stackable = true,
        usable = true,
        image = 'bandage.png',
        description = 'A clean bandage. Patches minor wounds.'
    },
    money = {
        label = 'Cash Stack',
        weight = 0,
        stackable = true,
        usable = false,
        image = 'money.png',
        description = 'A stack of marked bills. Purely cosmetic in your bag.'
    },
    radio = {
        label = 'Radio',
        weight = 800,
        stackable = false,
        usable = true,
        image = 'radio.png',
        description = 'A handheld radio for staying in touch with your crew.'
    },
    repairkit = {
        label = 'Repair Kit',
        weight = 5000,
        stackable = false,
        usable = true,
        image = 'repairkit.png',
        description = 'A vehicle repair kit. Fixes light to moderate damage.'
    }
}

-- Starter loadout granted the first time a citizen has no stored inventory rows.
-- Format: { container = 'player', slot = <int>, item = <name>, count = <int> }
Config.StarterItems = {
    { container = 'player', slot = 1, item = 'water',    count = 2 },
    { container = 'player', slot = 2, item = 'bread',    count = 2 },
    { container = 'player', slot = 3, item = 'phone',    count = 1 },
    { container = 'player', slot = 4, item = 'bandage',  count = 5 },
    { container = 'hotbar', slot = 1, item = 'water',    count = 1 },
}
