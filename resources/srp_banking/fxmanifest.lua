--[[
    srp_banking - fxmanifest
    Declares the resource manifest: dependencies, shared/client/server scripts and the NUI page.
    The shared @ox_lib/init.lua makes lib.* (callbacks, notify, progressBar) available everywhere,
    and config.lua is loaded shared so both client and server read the same settings.
]]

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'srp_banking - ATM and bank UI with deposit, withdraw, transfer and transaction history (server-authoritative)'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

client_scripts {
    'client/main.lua'
}

server_scripts {
server_script 'sv_transfer.lua'
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js'
}

dependencies {
    'qb-core',
    'oxmysql',
    'ox_lib',
    'ox_target'
}
