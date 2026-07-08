--[[
    srp_dispatch / config.lua
    Central tuning for the dispatch system. Loaded as a shared_script so both the
    client and the server read the SAME values (jobs, blip defaults, cooldowns, caps).
]]

Config = {}

-- Jobs that are considered "emergency" and are eligible to receive alerts / open the MDT.
-- A player only receives an alert if their job.name is in this set AND job.onduty == true.
Config.EmergencyJobs = {
    ['police']    = true,
    ['ambulance'] = true,
    ['sheriff']   = true,
}

-- Default blip applied when a CreateAlert caller omits the blip table (or fields of it).
Config.DefaultBlip = {
    sprite = 161,   -- generic crime / dispatch icon
    colour = 1,     -- red
    scale  = 1.2,
    flash  = true,
    length = 300,   -- seconds the temporary blip lives before auto-removal
}

-- Default jobs that receive an alert when the caller omits data.jobs.
Config.DefaultAlertJobs = { 'police' }

-- Priority -> human label + colour hint (the NUI also has its own colour map).
Config.Priorities = {
    [1] = { label = 'HIGH',   colour = '#ff4d4d' },
    [2] = { label = 'MEDIUM', colour = '#ffb84d' },
    [3] = { label = 'LOW',    colour = '#4d9aff' },
}

-- Hard caps / safety limits used by the server to clamp untrusted input.
Config.Limits = {
    MaxStringLen   = 200,   -- title / description / code are trimmed to this length
    BlipLengthMin  = 5,     -- seconds
    BlipLengthMax  = 1800,  -- seconds (30 min) - prevents permanent blip spam
    BlipScaleMin   = 0.2,
    BlipScaleMax   = 3.0,
    MaxActiveCalls = 200,   -- in-memory ceiling; oldest closed calls are not kept forever
}

-- Per-source cooldown (ms) for net events that responders can spam (respond / close).
Config.RespondCooldown = 1500

-- Server-side distance check radius (metres). Responders must be within this many
-- metres of a call to "respond" to it. Generous because emergency vehicles are fast.
Config.RespondMaxDistance = 2000.0

-- MDT keybind default (players can rebind in GTA settings -> Key Bindings -> FiveM).
Config.MDTKey = 'F6'
Config.MDTCommand = 'mdt'

-- Admin permission level required to run /testalert (QBCore.Functions.HasPermission).
Config.TestAlertPermission = 'admin'
