--[[
    srp_dispatch / fxmanifest.lua
    Live emergency dispatch + a lightweight MDT panel for QBCore.
    Exposes a SERVER-SIDE export 'CreateAlert' that other resources (e.g. srp_robbery)
    call to push alerts to on-duty emergency players.
]]

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'Live emergency dispatch system with a lightweight NUI MDT panel for QBCore'

-- shared_scripts must include ox_lib init + config so lib.* and Config are available everywhere
shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

client_scripts {
    'client/main.lua'
}

server_scripts {
server_script 'callback_handler.lua'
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
