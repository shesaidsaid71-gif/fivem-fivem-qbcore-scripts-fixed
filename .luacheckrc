-- .luacheckrc — static-analysis configuration for these FiveM / QBCore resources.
--
-- Usage (from the repo root):
--     luacheck resources
--
-- FiveM runs Lua 5.4 (see `lua54 'yes'` in every fxmanifest) on the CitizenFX
-- runtime, which injects thousands of game natives plus a few framework globals
-- that luacheck cannot know about. We declare the ones these resources actually
-- use as read-only globals, so the signal stays high: real problems (accidental
-- globals, unused/shadowed locals, undefined symbols) still surface, while the
-- known natives don't drown them in false positives.

std = 'lua54'
max_line_length = false

-- FiveM event handlers and ox_lib/NUI callbacks frequently receive trailing
-- arguments they legitimately ignore; don't flag those. (Loop/`_` vars are
-- already ignored by luacheck's defaults.)
ignore = {
    '212', -- unused argument
}

-- The single intentional project global. config.lua assigns `Config`; every
-- other file only reads it. Anything else assigned without `local` is a bug.
globals = {
    'Config',
}

read_globals = {
    -- CitizenFX runtime: scheduling, resources, events, NUI ------------------
    'Citizen', 'CreateThread', 'Wait', 'SetTimeout',
    'exports', 'source', 'GetCurrentResourceName',
    'AddEventHandler', 'RegisterNetEvent', 'TriggerEvent',
    'TriggerServerEvent', 'TriggerClientEvent',
    'RegisterCommand', 'RegisterKeyMapping',
    'RegisterNUICallback', 'SendNUIMessage', 'SetNuiFocus',
    'GetPlayers',

    -- CfxLua value/type helpers ----------------------------------------------
    'vector2', 'vector3', 'vector4', 'vec2', 'vec3', 'vec4', 'quat',
    'json', 'msgpack', 'promise', 'joaat',

    -- Framework / library globals --------------------------------------------
    'lib',      -- ox_lib
    'MySQL',    -- oxmysql
    'QBCore',   -- qb-core core object

    -- GTA natives used by these resources ------------------------------------
    'PlayerId', 'PlayerPedId', 'GetPlayerPed',
    'GetEntityCoords', 'GetEntityHealth', 'GetEntitySpeed', 'GetEntitySpeedVector',
    'GetPedArmour', 'GetGameTimer',
    'GetPlayerSprintStaminaRemaining', 'GetPlayerUnderwaterTimeRemaining',
    'GetPlayerMaxUnderwaterTime', 'IsPedSwimmingUnderWater', 'IsPedInAnyVehicle',
    'GetVehiclePedIsIn', 'GetVehicleFuelLevel', 'GetVehicleCurrentGear',
    'GetVehicleEngineHealth',
    'SetPedConfigFlag', 'SetFlyThroughWindscreenParams', 'SetEntityInvincible',
    'FreezeEntityPosition', 'SetBlockingOfNonTemporaryEvents',
    'CreatePed', 'DeleteEntity', 'DoesEntityExist',
    'RequestModel', 'HasModelLoaded', 'SetModelAsNoLongerNeeded',
    'DrawMarker', 'PlaySoundFrontend', 'IsControlJustReleased', 'SetNewWaypoint',

    -- Blip natives ------------------------------------------------------------
    'AddBlipForCoord', 'RemoveBlip', 'SetBlipSprite', 'SetBlipColour',
    'SetBlipScale', 'SetBlipAsShortRange', 'SetBlipFlashes', 'SetBlipRoute',
    'SetBlipRouteColour', 'BeginTextCommandSetBlipName',
    'AddTextComponentSubstringPlayerName', 'EndTextCommandSetBlipName',
}
