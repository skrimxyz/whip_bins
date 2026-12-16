fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'whip_bins'
description 'Open, close and search street bins and dumpsters'
version '1.8.1'

dependency 'whip_core'
dependency 'oxmysql'
whip_requires '1.6.2'
whip_updates 'skrimxyz/whip_bins'

shared_scripts {
    '@whip_core/lib/satellite.lua',
    'config.lua',
    'shared/settings.lua',
}
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/stash.lua',
    'server/admin.lua',
    'server/main.lua',
}
client_scripts {
    'client/main.lua',
    'client/admin.lua',
}
