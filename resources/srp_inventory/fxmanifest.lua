--[[
    srp_inventory - fxmanifest.lua
    Server-authoritative QBCore inventory with a React + TypeScript NUI.
    Serves the Vite-built bundle from web/dist and wires up the Lua client/server.
]]

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'Server-authoritative QBCore inventory with drag & drop, 5-slot hotbar and a weight system (React + TypeScript NUI).'

-- Serve the compiled React app produced by `vite build` (outDir 'dist', assetsDir 'assets').
ui_page 'web/dist/index.html'

files {
    'web/dist/index.html',
    'web/dist/assets/*'
}

-- ox_lib must load first so lib.* (callback, notify, progressBar) is available everywhere.
shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

client_scripts {
    'client/main.lua'
}

server_scripts {
server_script 'sv_itemsync.lua'
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

dependencies {
    'qb-core',
    'oxmysql',
    'ox_lib',
    'ox_target'
}
