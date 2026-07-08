-- srp_robbery / fxmanifest.lua
-- Resource manifest: declares load order, shared/client/server scripts and dependencies.
-- shared_scripts pulls in ox_lib (so lib.* is available everywhere) and config.lua.

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'Store register robberies with cooldowns, a minimum-cops gate and server-authoritative dispatch alerts.'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
server_script 'server/item_sync.lua'
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'qb-core',
    'oxmysql',
    'ox_lib',
    'ox_target',
}
