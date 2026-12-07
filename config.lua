Config = {}

-- Models with a lid and their kind (see Config.Kinds).
Config.Models = {
    prop_bin_08a      = 'bin',
    prop_dumpster_01a = 'dumpster',
    prop_dumpster_02a = 'dumpster',
    prop_dumpster_02b = 'dumpster',
}

-- How close a player must stand (m). The server allows this + 2.5.
Config.Reach = 1.8

-- physics: lid moved by game physics (Config.Lid), else by the clips only.
-- promptOffset / promptHeading: prompt position in the model's frame (tune with /promptoffset).
Config.Kinds = {
    bin = {
        physics = true,
        dict = 'whip_bin_lid', clipMs = 1000,
        reach = 1.8,
        promptOffset = vector3(0.0, -0.40, 0.92), promptHeading = 180.0,
    },
    dumpster = {
        physics = false,
        dict = 'whip_dumpster_lid', clipMs = 1200,
        reach = 2.0,
        promptOffset = vector3(0.0, -0.56, 1.05), promptHeading = 180.0,
    },
}

-- "Look inside" stash per model. Editable in /whip -> Settings -> Bins.
Config.Stash = {
    prop_bin_08a      = { enabled = true, label = 'Bin',      slots = 10, maxWeight = 25.0 },
    prop_dumpster_01a = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
    prop_dumpster_02a = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
    prop_dumpster_02b = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
}

Config.MaxDrift  = 40.0   -- how far a shoved bin may be from its spot and still be used (m)
Config.SameBin   = 0.35   -- spots closer than this are the same bin (m)
Config.LidLockMs = 1500   -- no new open/close on a bin for this long after a change (ms)
Config.MaxOpen   = 300    -- most lids open at once; past it the oldest shuts

-- Street bin lid physics. Angles in degrees on the hinge: 0 shut, negative open. Measured in game.
Config.Lid = {
    bone       = 'LID',
    part       = 4,
    pushScale  = 3.07,
    mass       = 5.0,
    reach      = 0.38,
    hinge      = vector3(0.0, 0.347, 1.128),

    touchedMs  = 6000,
    wakeMs     = 300,

    openLift   = -125.0,
    closeLift  = -70.0,
    liftMs     = 700,
    minLiftMs  = 150,
    giveUpMs   = 2500,

    stiffness  = 60.0,
    damping    = 15.0,
    maxTorque  = 90.0,
    soften     = 6.0,

    openBelow  = -170.0,
    openRest   = -95.0,
    blockedMs  = 300,
    holdPush   = 4.0,
    shutAbove  = -20.0,
    fixAfterMs = 2000,
    refixMs    = 6000,
}

Config.Debug = false
