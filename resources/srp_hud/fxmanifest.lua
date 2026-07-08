-- srp_hud :: fxmanifest.lua
-- Low-resmon status + vehicle HUD for QBCore.
-- Declares the NUI page, shared/client scripts and dependencies.
-- There is NO server script on purpose: this resource is purely client-side
-- presentation (it only LISTENS to events fired by other resources / the core),
-- so there is no money or reward logic to protect here.

fx_version 'cerulean'
game 'gta5'
lua54 'yes'
author 'Henny Wijnfles'
version '1.0.0'
description 'Clean, low-resmon QBCore status + vehicle HUD (vanilla NUI, no build step)'

-- '@ox_lib/init.lua' gives us lib.* (notify, etc.) on the client.
-- config.lua is shared so both Lua and (indirectly) the loop logic read the same options.
shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

server_script 'server/sv_status.lua'
client_scripts {
    'client/main.lua',
    'client/vehicle.lua',
}

-- NUI page + every asset it references. All files below MUST exist.
ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
}

dependencies {
    'qb-core',
    'ox_lib',
}
