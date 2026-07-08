--[[
    srp_delivery - fxmanifest.lua
    Manifest for the courier/delivery job resource.
    Declares load order so ox_lib (lib.*) and config.lua are available to every script.
]]

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'Courier/delivery job with XP, levels, scaling payouts and full server-side anti-abuse'

-- shared_scripts must come first so lib.* and Config exist for both client and server
shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

client_scripts {
    'client/main.lua'
}

server_scripts {
server_script 'config_helper.lua'
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

dependencies {
    'qb-core',
    'oxmysql',
    'ox_lib',
    'ox_target'
}
