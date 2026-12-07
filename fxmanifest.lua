fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'whip_bins'
description 'Open, close and search street bins and dumpsters'
version '1.7.4'

dependency 'whip_core'
dependency 'oxmysql'
whip_requires '1.0'

shared_scripts {
    '@whip_core/lib/satellite.lua',
    'config.lua',
    'shared/settings.lua',
}
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/stash.lua',
    'server/main.lua',
}
client_script 'client/main.lua'
