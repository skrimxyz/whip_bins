Config = {}

-- The models whose lid opens, and what kind each is (see Config.Kinds).
--   prop_bin_08a: a GTA fragment with a LID part on a hinge (part 4, 5 kg): the physics moves it.
--   prop_dumpster_01a / 02a / 02b: given a Lid bone by this resource (stream/prop_dumpster_*.yft: the map's own
--   models with their lid skinned to a hinge bone, as Rockstar did for a later DLC dumpster, and rubbish inside): a clip
--   moves it.
Config.Models = {
    prop_bin_08a      = 'bin',
    prop_dumpster_01a = 'dumpster',
    prop_dumpster_02a = 'dumpster',
    prop_dumpster_02b = 'dumpster',
}

-- How close the player must stand to use a lid (metres). The server's check allows this + 2.5 from the bin's spot.
Config.Reach = 1.8

-- Each kind:
--   physics        true: the lid is pushed by the game's physics (Config.Lid); false: moved by the clips only
--   dict, clipMs   its clips (stream/<dict>.ycd: 'open' and 'close') and their length
--   reach          how close to its prompt (metres; at most Config.Reach + 2)
--   promptOffset   the prompt is a sign on the front (the side the lid opens from: the hinge is at the back), just
--   promptHeading  under the lid's lip, turning with it. Offset in the model's own frame: x across, y forward/back
--                  (front is -y), z up from its foot (metres). Heading: the sign's turn from its facing (180 = looking
--                  out of the front). To fine-tune in game: look at one and run /promptoffset (developer mode).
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

-- WHAT IS INSIDE: with its lid open, a bin can be searched ("Look inside"), a stash of its own, kept in the
-- database (it stays after a restart). Per model:
--   enabled     false: no "Look inside" on that model
--   label       the name at the top of its inventory panel
--   slots       how many slots it has
--   maxWeight   kg it holds at most
-- Changed in game: /whip -> Settings -> Bins. Lowering the slots never hides what is already inside: a bin keeps as
-- many slots as its last used one until it is emptied.
Config.Stash = {
    prop_bin_08a      = { enabled = true, label = 'Bin',      slots = 10, maxWeight = 25.0 },
    prop_dumpster_01a = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
    prop_dumpster_02a = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
    prop_dumpster_02b = { enabled = true, label = 'Dumpster', slots = 30, maxWeight = 150.0 },
}

-- How far a bin may stand from its spot (metres) and still be used: a car can shove one a long way. The server holds
-- the player to where the bin stands now, and refuses one claimed farther than this from its spot.
Config.MaxDrift = 40.0

-- Two spots this close (metres) are the same bin. Less than a bin's width (about 0.75 m), so two bins standing side
-- by side stay two bins.
Config.SameBin = 0.35

-- After a lid is opened or shut, the bin can't be opened or shut again for this long (ms): the lid finishes its move
-- first, no spamming. The prompt is hidden meanwhile (and while the lid moves); held on the server too, for everyone.
Config.LidLockMs = 1500

-- At most this many lids open at once on the server (the oldest shuts first past it).
Config.MaxOpen = 300

-- THE BIN'S LID (kind 'bin'), MOVED BY THE GAME'S PHYSICS: a push on its middle, worked out every frame so the lid follows a smooth
-- lift (like a hand), then let go past upright: it falls the rest of the way by itself, slowed a little before it lands.
-- Angles in degrees on the hinge: 0 is shut, negative opens (-270 hangs straight down the back).
Config.Lid = {
    bone       = 'LID',    -- the lid's bone
    part       = 4,        -- its physics part (fragment child) in prop_bin_08a
    pushScale  = 3.07,     -- the game's scale for the push on the lid's middle (measured in game: 2026-12-07)
    mass       = 5.0,      -- kg (the model's)
    reach      = 0.38,     -- metres from the hinge to the lid's centre of mass (the model's)
    hinge      = vector3(0.0, 0.347, 1.128),   -- the hinge in the bin's frame (the model's LID bone)

    touchedMs  = 6000,     -- a bin that moved (touched, kicked) this recently has its physics awake
    wakeMs     = 300,      -- how long a sleeping bin gets to wake (its lid bone to appear) before the clip is used

    openLift   = -125.0,   -- opening: lifted to here (past upright), then it falls back against the bin
    closeLift  = -70.0,    -- closing: lifted back over to here, then it drops shut
    liftMs     = 700,      -- how long the whole lift takes (from fully shut, or fully open on the bin's back)
    minLiftMs  = 150,      -- and the shortest one (a lid leaning on a wall, near upright, goes this fast)
    giveUpMs   = 2500,     -- a move that has not got there by then stops

    stiffness  = 60.0,     -- N m per radian off the lift's path
    damping    = 15.0,     -- N m per radian/second
    maxTorque  = 90.0,     -- N m, never more
    soften     = 6.0,      -- N m per radian/second against the fall, in its last 40 degrees

    openBelow  = -170.0,   -- a lid further than this is fully open (lying on the bin's back)
    openRest   = -95.0,    -- past this (just past upright) an open lid rests by itself: open, even against a wall
    blockedMs  = 300,      -- a lid stopped short of its path this long is blocked (something behind the bin)
    holdPush   = 4.0,      -- N m pressing a lid blocked before upright against what blocks it (so it can't fall shut)
    shutAbove  = -20.0,    -- a lid nearer than this is shut
    fixAfterMs = 2000,     -- a settled lid the wrong way (knocked shut, or popped open) this long is put right
    refixMs    = 6000,     -- and not put right again sooner than this (a lid wedged by something stays as it is)
}

-- Print the lid's angle and torque in F8 while it moves (for tuning the figures above).
Config.Debug = false
