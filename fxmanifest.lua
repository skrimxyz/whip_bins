-- whip_bins: open and close the lid of the street bins (prop_bin_08a) and dumpsters (prop_dumpster_01a, 02a, 02b), for everyone
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'whip_bins'
description 'A prompt on the street bins and dumpsters to open or close their lid; the lid swings open and shut, the same for every player'
version '1.7.4'

-- HOW IT WORKS: the bin's lid is its own physics part on a hinge. Opening, the game's physics turns it (a torque worked
-- out every frame along a smooth lift, then let go past upright to fall back against the bin); closing, the same the
-- other way. So the lid is really open: kicked or knocked over, it stays open. The server keeps which bins are open and
-- tells every player, also one joining later. A server restart shuts every lid (what is inside stays).
-- The lid is pushed by a force on its middle (Config.Lid.pushScale, measured in game). A bin that won't wake has its
-- lid moved by the clips in stream/whip_bin_lid.ycd instead (built by bin_model/build_lid_anim.py + convert_ycd.ps1).
-- DUMPSTERS: stream/prop_dumpster_01a.yft, 02a.yft and 02b.yft replace the map's own dumpsters with the same models
-- given a Lid bone on the hinge (their lid skinned to it, as Rockstar did for a later DLC dumpster; physics, masses and
-- textures kept) and rubbish inside, and stream/whip_dumpster_lid.ycd moves it. Both built by dumpster_model/build_dumpsters.py +
-- convert.ps1. A player who had the old models loaded must reconnect to get the new ones (a restart is not enough).
-- INSIDE: an open bin can be searched ("Look inside"): a stash of its own per bin, kept in the database (tables
-- whip_bins_stashes and whip_bins_items), its slots and weight per model on /whip -> Settings -> Bins.

dependency 'whip_core'      -- starts whip_core first; a whip_core restart restarts this resource too
dependency 'oxmysql'        -- what is inside the bins is kept in the database
whip_requires '1.0'         -- the setup report flags an older whip_core

shared_scripts {
    '@whip_core/lib/satellite.lua',   -- Whip.register, Whip.core
    'config.lua',
    'shared/settings.lua',            -- /whip -> Settings -> Bins (the stash in each model)
}
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/stash.lua',               -- what is inside each bin (a stash of its own, kept in the database)
    'server/main.lua',
}
client_script 'client/main.lua'
