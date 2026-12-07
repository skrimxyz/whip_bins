-- Client: one prompt riding each bin (or dumpster), and its lid moved: a bin's by the game's own physics, a dumpster's
-- by a clip (Config.Kinds).
--
-- A bin is known by its SPOT: where it stood when this game first saw it (GTA puts a map bin back on that spot each
-- time it streams in). A bin bumped or kicked keeps its entity handle, so it stays the same bin with the same one
-- prompt (at.entity rides it and turns with it), and its lid state follows it: the server knows bins by spot too.
--
-- WHY PHYSICS AND NOT A CLIP: a clip moves only the lid that is drawn. The physics' own lid stayed shut, so the moment
-- a kick woke the bin up, the physics drew its shut lid until the bin settled again. Moved by a push on its middle,
-- the lid is really open: kicked, knocked over, it stays open, and the bin is never held still.
--
-- THE PUSH: a force on the lid's middle, square to it, worked out from the torque wanted on the hinge (found in game by
-- trying each kind of push: a plain torque on the lid part does nothing on these bins). A bin left alone sleeps (no
-- skeleton, pushes do nothing): it is woken first (see wake). A bin that doesn't
-- wake has its lid moved by the clip in stream/whip_bin_lid.ycd instead, held while open (the bin is never frozen).
--
-- INSIDE: an open bin's prompt also has "Look inside" (once its lid has stopped): the bin's own stash, kept by the
-- server (server/stash.lua). See syncStash.
--
-- DUMPSTERS: their lid is moved by a clip only (stream/whip_dumpster_lid.ycd). Their lid is held to the body in the
-- physics (as Rockstar's own animated dumpster), so a knock never shows a different lid than the clip's.

local L = Config.Lid
local SCAN_MS = 2500          -- how often the bins around are looked for, on foot
local SCAN_FAST_MS = 1000     -- and when moving fast (a car): new bins stream in sooner
local FAST = 8.0              -- m/s: moving fast
local RESCAN_MOVE = 5.0       -- the whole object pool is only gone through again after the player moved this far...
local RESCAN_MS = 10000       -- ...or this long after the last time (objects can stream in while standing still)
local CHECK_MS = 500          -- how often a settled lid near the player is checked against the server's word
local RANGE = 30.0            -- bins this close get a prompt (and their lid kept the server's way)
local DROP = RANGE + 10.0     -- and lose it past this
local CHECK_RANGE = 25.0      -- lids this close are kept the way the server says
local G = 9.81

local open = {}               -- [server id] = { id, x, y, z }: the server's open bins (by spot)
local bins = {}               -- [entity] = { spot, kind, model, action, isOpen, ... }: the bins with a prompt
local spots = {}              -- [entity] = { spot, model }: each bin's spot, kept while its entity lives (see track)
local moving = {}             -- [entity] = the move driving its lid now (a newer move takes over)
local wanted = {}             -- model hash (unsigned) -> its kind (Config.Kinds)
local modelName = {}          -- model hash (unsigned) -> its name (Config.Models, Config.Stash)
local models = {}             -- the model names, for the cheap "any near?" look
local ready = false           -- whip_core is up (Whip.register ran): prompts can be added
local function uhash(h) return (math.tointeger(h) or 0) & 0xFFFFFFFF end
for m, kind in pairs(Config.Models) do
    wanted[uhash(joaat(m))] = assert(Config.Kinds[kind], 'no Config.Kinds.' .. tostring(kind))
    modelName[uhash(joaat(m))] = m
    models[#models + 1] = joaat(m)
end

local function near(a, b)
    return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 <= Config.SameBin * Config.SameBin
end

local function openAt(spot)
    for _, b in pairs(open) do
        if near(b, spot) then return true end
    end
    return false
end

-- ============================================================================================ the lid's angle

local boneRot = GetEntityBoneObjectRotation or GetEntityBoneRotationLocal

--- A bone turn read as the hinge's angle in degrees, 0 shut to -270. The game gives a turn about X alone either as
--- (a, 0, 0) or as (180 - a, 180, 180), so both are read back to one number.
local function asAngle(r)
    local a = (math.abs(r.y) > 90.0) and (180.0 - r.x) or r.x
    return ((a + 330.0) % 360.0) - 330.0
end

local function lidAngle(entity, bone)
    return asAngle(boneRot(entity, bone))
end

local function smooth(u) return u * u * (3.0 - 2.0 * u) end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- ============================================================================================ pushing the lid

--- Where the lid's centre is, in the bin's frame, at hinge angle th (degrees), and which way it moves as th grows.
local function lidPoint(th)
    local t = math.rad(th)
    local h = L.hinge
    return vector3(h.x, h.y - L.reach * math.cos(t), h.z - L.reach * math.sin(t)),
           vector3(0.0, math.sin(t), -math.cos(t))
end

--- One frame's torque on the hinge (N m about the bin's X: negative opens), handed to the game as a force on the lid's
--- middle, square to the lid (torque / reach), on the lid's own physics part. L.pushScale is the game's scale for it.
local function twist(entity, torque, th)
    local at, dir = lidPoint(th)
    local f = dir * (torque * L.pushScale / L.reach)
    ApplyForceToEntity(entity, 0, f.x, f.y, f.z, at.x, at.y, at.z, L.part, true, true, false, false, true)
end

local function loadDict(dict)
    if HasAnimDictLoaded(dict) then return true end
    RequestAnimDict(dict)
    local giveUp = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < giveUp do Wait(0) end
    return HasAnimDictLoaded(dict)
end

--- Wake a bin up, as walking into it does. GTA keeps a map bin as one solid piece, asleep, until something touches it:
--- a sleeping bin has no skeleton (no LID bone) and a push on it does nothing. ONE way in: the bin is held still for a
--- single frame and let go, with its physics set to wake the moment it is let go (the game's own
--- SetActivateObjectPhysicsAsSoonAsItIsUnfrozen). Nothing shows: one frame, then it is as free as before.
local rouseFails = 0      -- sleeping bins that didn't wake; at 2, waking stops and sleeping bins get the clip

local function wake(entity)
    SetEntityDynamic(entity, true)
    SetActivateObjectPhysicsAsSoonAsItIsUnfrozen(entity, true)
    FreezeEntityPosition(entity, true)
    CreateThread(function()
        Wait(0)
        if DoesEntityExist(entity) then
            FreezeEntityPosition(entity, false)
            ActivatePhysics(entity)
        end
    end)
end

--- The lid's bone, waking the bin for it if it sleeps. -1 if it doesn't come (then the clip moves the lid).
local function rouse(entity)
    local bone = GetEntityBoneIndexByName(entity, L.bone)
    if bone ~= -1 then return bone end
    if rouseFails >= 2 then return -1 end
    wake(entity)
    local t0, since = GetGameTimer(), nil
    while GetGameTimer() - t0 < L.wakeMs + 300 do
        Wait(0)
        if not DoesEntityExist(entity) then return -1 end
        if GetEntityBoneIndexByName(entity, L.bone) ~= -1 then
            since = since or GetGameTimer()
            if GetGameTimer() - since >= 300 then return GetEntityBoneIndexByName(entity, L.bone) end   -- it stays
        else
            since = nil
        end
    end
    rouseFails = rouseFails + 1
    return -1
end

-- ============================================================================================ the animation (fallback)

--- The lid by the clip: a dumpster's always, a bin's only when it won't wake (its physics can't be pushed). `snap`
--- puts it in place. The open clip is held on its last frame; the close clip is taken off once it has played.
local function playClip(entity, kind, opening, snap)
    local dict = kind.dict
    if not DoesEntityExist(entity) or not loadDict(dict) then return end
    if opening then
        StopEntityAnim(entity, 'close', dict, 0.0)
        PlayEntityAnim(entity, 'open', dict, 8.0, false, true, false, snap and 0.999 or 0.0, 0)
    else
        StopEntityAnim(entity, 'open', dict, 0.0)
        PlayEntityAnim(entity, 'close', dict, 8.0, false, true, false, snap and 0.999 or 0.0, 0)
        SetTimeout(snap and 0 or kind.clipMs + 100, function()
            local bin = bins[entity]
            if DoesEntityExist(entity) and not (bin and bin.isOpen) then StopEntityAnim(entity, 'close', dict, 0.0) end
        end)
    end
    ForceEntityAiAndAnimationUpdate(entity)
end

-- ============================================================================================ moving the lid

--- A lid stopped before upright by something behind the bin (it would fall shut by itself) is held up against it:
--- each frame, its weight is carried and it is pressed lightly the open way (L.holdPush N m). Held while the bin is
--- open and near; let go if the lid gets past upright after all (whatever stopped it moved away: it then rests open).
local function holdUp(entity)
    local bin = bins[entity]
    if not bin or bin.holding then return end
    bin.holding = true
    CreateThread(function()
        local bone = GetEntityBoneIndexByName(entity, L.bone)
        local last = GetGameTimer()
        while bins[entity] == bin and bin.isOpen and bin.hold and bone ~= -1 and DoesEntityExist(entity)
            and #(GetEntityCoords(entity) - GetEntityCoords(PlayerPedId())) < CHECK_RANGE do
            local now = GetGameTimer()
            local dt = math.max(now - last, 1) / 1000.0
            last = now
            if not moving[entity] then
                local th = lidAngle(entity, bone)
                if th <= L.openRest - 10.0 then bin.hold = nil break end
                local tq = -L.mass * G * L.reach * math.cos(math.rad(th)) - L.holdPush
                twist(entity, clamp(tq, -L.maxTorque, L.maxTorque), th)
            end
            Wait(0)
        end
        bin.holding = nil
    end)
end

--- Drive the lid open or shut: a smooth lift to past upright, then let go, slowed a little at the end of its fall.
--- A bin that won't wake has its lid moved by the clip instead.
local drive
function drive(entity, opening, snap)
    local me = {}
    moving[entity] = me
    local kind = bins[entity] and bins[entity].kind or Config.Kinds.bin
    if not kind.physics then
        -- a dumpster: the clip, and the lid counts as moving (prompt hidden) until it has played
        local bin = bins[entity]
        if bin then bin.clip = true end
        playClip(entity, kind, opening, snap)
        SetTimeout(snap and 0 or kind.clipMs, function()
            if moving[entity] == me then moving[entity] = nil end
        end)
        return
    end
    CreateThread(function()
        local bone = rouse(entity)
        if moving[entity] ~= me then return end
        local bin = bins[entity]
        if bone == -1 then
            -- asleep and nothing wakes it: the clip moves the lid (held while it is open)
            moving[entity] = nil
            if bin then bin.clip = true playClip(entity, kind, bin.isOpen, snap) else playClip(entity, kind, opening, snap) end
            return
        end
        if bin and bin.clip and not opening and not (bin.touched and GetGameTimer() - bin.touched < L.touchedMs) then
            -- held open by the clip and never touched since: the clip shuts it too (its skeleton is the clip's own)
            moving[entity] = nil
            bin.clip = nil
            playClip(entity, kind, false, snap)
            return
        end
        local from = lidAngle(entity, bone)
        -- already the way it should be (an open lid resting past upright, on the bin's back or on whatever stands
        -- behind it; a shut one shut): leave it be
        if (opening and from <= L.openRest) or (not opening and from >= L.shutAbove) then
            if moving[entity] == me then moving[entity] = nil end
            return
        end
        local start = GetGameTimer()
        local began, stirred = start, false
        local stuckSince = nil
        -- a bin left alone falls asleep again (and a push on a sleeping bin does nothing): woken first, every time
        -- (one frame held, nothing shows), also a lid leaning on a wall
        wake(entity)
        local lift = opening and L.openLift or L.closeLift
        local prev, prevAt = from, start
        local lifting = opening and from > lift or (not opening and from < lift)
        local aim = lift + (opening and -20.0 or 20.0)   -- the path goes a little past where it is let go
        -- the lift takes its time by the way it has to go: a lid leaning on a wall, already near upright, is over
        -- in a moment instead of the whole swing's time
        local full = opening and math.abs(aim) or math.abs(aim + 265.0)
        local liftMs = math.max(L.minLiftMs, L.liftMs * math.min(1.0, math.abs(aim - from) / full))
        while DoesEntityExist(entity) and moving[entity] == me do
            local now = GetGameTimer()
            if now - began > L.giveUpMs then break end
            local th = lidAngle(entity, bone)
            if not stirred then
                if math.abs(th - from) >= 1.0 then
                    stirred = true
                    local b = bins[entity]
                    if b and b.clip then
                        -- the physics has the lid now (the bin was touched): the clip goes
                        b.clip = nil
                        StopEntityAnim(entity, 'open', kind.dict, 0.0)
                    end
                else
                    start = now - 100   -- the lift's path waits at its start until the lid moves
                end
            end
            local dt = math.max(now - prevAt, 1) / 1000.0
            local w = math.rad(th - prev) / dt
            prev, prevAt = th, now

            local torque = 0.0
            if lifting then
                -- past the top: gravity takes it from here
                if (opening and th <= lift) or (not opening and th >= lift) then
                    lifting = false
                else
                    local target = from + (aim - from) * smooth(math.min(1.0, (now - start) / liftMs))
                    torque = L.stiffness * math.rad(target - th) - L.damping * w
                        - L.mass * G * L.reach * math.cos(math.rad(th))     -- what gravity pulls back
                    -- something in the way (a wall, a fence behind the bin): the lid stops well short of its path
                    if stirred and now - start > 250 and math.abs(w) < 0.4 and math.abs(target - th) > 8.0 then
                        stuckSince = stuckSince or now
                    else
                        stuckSince = nil
                    end
                    if stuckSince and now - stuckSince >= L.blockedMs then
                        if opening and th > L.openRest then
                            -- stopped before upright: it would fall shut, so it is held up against what stops it
                            local b = bins[entity]
                            if b then b.hold = true end
                            if moving[entity] == me then moving[entity] = nil end
                            holdUp(entity)
                            return
                        end
                        break   -- past upright it rests on what is behind it; a lid that won't shut stays
                    end
                end
            end
            if not lifting then
                -- falling: done once it has landed; slowed in the last 40 degrees
                local landed = opening and th <= L.openRest or (not opening and th >= L.shutAbove)
                if landed and math.abs(w) < 0.3 then break end
                local last = opening and th < L.openBelow + 40.0 or (not opening and th > L.shutAbove - 40.0)
                if last then torque = -L.soften * w end
            end
            torque = clamp(torque, -L.maxTorque, L.maxTorque)
            if torque ~= 0.0 then twist(entity, torque, th) end
            if Config.Debug then print(('[whip_bins] lid %.0f deg  %.1f rad/s  torque %.1f'):format(th, w, torque)) end
            Wait(0)
        end
        if moving[entity] == me then moving[entity] = nil end
    end)
end

-- ============================================================================================ prompts

-- "LOOK INSIDE": a second choice on the same prompt, under the lid's ("Close lid" stays first: E is the lid unless the
-- player scrolls down to it). It is put in the prompt's list only once the lid is open and has stopped (and the press
-- lock is over), and taken out the moment the lid is told to shut. Not by a canInteract of its own: WHIP keeps each
-- option's canInteract answer for up to half a second, so just after the lid stopped the lid's choice could still be
-- "no" while "Look inside" was already "yes", and the prompt then offered "Look inside" alone - a press meant for the
-- lid opened the stash. Changing the list makes WHIP ask both again at once, and puts the selection back on the first.
local LID_OPTION = { id = 'lid' }   -- its label, icon and press are the action's (relabel)

--- Should this bin's prompt offer "Look inside" now?
local function wantsStash(entity, bin)
    local s = Config.Stash[bin.model]
    return bin.isOpen and not moving[entity] and GetGameTimer() >= (bin.lockedUntil or 0)
        and s ~= nil and s.enabled ~= false
end

--- Put "Look inside" in the prompt's list or take it out, when that changed.
local function syncStash(entity, bin)
    local want = wantsStash(entity, bin) and true or false
    if (bin.stashShown or false) == want then return end
    bin.stashShown = want
    local options = { LID_OPTION }
    if want then
        options[2] = {
            id = 'stash', label = 'Look inside', icon = 'stash',
            onSelect = function()
                local b = bins[entity]
                if not b or not b.isOpen or moving[entity] then return end
                local at = GetEntityCoords(entity)   -- where it stands now (a car may have shoved it off its spot)
                TriggerServerEvent('whip_bins:stash', b.spot.x, b.spot.y, b.spot.z, b.model, at.x, at.y, at.z)
            end,
        }
    end
    Whip.core:UpdateAction(bin.action, { options = options })
end

local function relabel(bin)
    Whip.core:UpdateAction(bin.action, {
        label = bin.isOpen and 'Close lid' or 'Open lid',
        icon  = bin.isOpen and 'bin' or 'bin_open',
    })
end

--- A bin's lid state changed (the server said): change the prompt, move the lid.
local function setState(entity, isOpen, snap)
    local bin = bins[entity]
    if not bin or bin.isOpen == isOpen then return end
    bin.isOpen = isOpen
    bin.wrongSince = nil
    bin.hold = nil
    bin.watchUntil = GetGameTimer() + L.giveUpMs + L.fixAfterMs + 2000   -- checked until the move is surely over
    bin.lockedUntil = GetGameTimer() + Config.LidLockMs                    -- no new press until the lid is done
    relabel(bin)
    if not isOpen then
        syncStash(entity, bin)   -- shutting: "Look inside" goes at once
    else
        -- opening: added once the press lock is over, if the lid has stopped by then (else by the check loop)
        SetTimeout(Config.LidLockMs + 50, function()
            if bins[entity] == bin then syncStash(entity, bin) end
        end)
    end
    drive(entity, isOpen, snap)
end

local function forget(entity)
    local bin = bins[entity]
    if not bin then return end
    bins[entity] = nil
    Whip.core:RemoveAction(bin.action)
end

local function track(entity, kind)
    -- Its spot: where it stood when this game first saw it. A bin shoved off it (by a car) and left behind keeps its
    -- entity while it stays streamed in, so coming back to it finds the same spot, not where it was shoved to (that
    -- would make it another bin, with another stash). A new entity (streamed back in, on its spot) starts again.
    local model = GetEntityModel(entity)
    local here = GetEntityCoords(entity)
    local known = spots[entity]
    if not known or known.model ~= model or #(here - known.spot) > Config.MaxDrift then
        known = { spot = here, model = model }
        spots[entity] = known
    end
    local spot = known.spot
    local id = ('bin_%d_%d_%d'):format(math.floor(spot.x * 10 + 0.5), math.floor(spot.y * 10 + 0.5), math.floor(spot.z * 10 + 0.5))
    local bin = { spot = spot, kind = kind, model = modelName[uhash(model)], action = id, isOpen = openAt(spot) }
    bins[entity] = bin
    local ok, why = Whip.core:AddAction({
        id       = id,
        group    = 'bins',
        at       = { entity = entity, offset = kind.promptOffset, heading = kind.promptHeading },
        reach    = kind.reach,
        label    = bin.isOpen and 'Close lid' or 'Open lid',
        icon     = bin.isOpen and 'bin' or 'bin_open',
        press    = true,
        -- hidden while the lid is moving (and for Config.LidLockMs after a press): no spamming. WHIP asks this about
        -- twice a second near the prompt and again on a press; it is only two table lookups.
        canInteract = function()
            local b = bins[entity]
            return b ~= nil and not moving[entity] and GetGameTimer() >= (b.lockedUntil or 0)
        end,
        onSelect = function()
            local b = bins[entity]
            if not b then return end
            -- canInteract already hides the prompt then; this holds a press that slips in between its asks too
            local t = GetGameTimer()
            if moving[entity] or t < (b.lockedUntil or 0) then return end
            b.lockedUntil = t + Config.LidLockMs
            local at = GetEntityCoords(entity)   -- where it stands now (a car may have shoved it off its spot)
            TriggerServerEvent('whip_bins:lid', b.spot.x, b.spot.y, b.spot.z, not b.isOpen, at.x, at.y, at.z)
        end,
        onGone   = function() bins[entity] = nil end,
        options  = { LID_OPTION },
    })
    if not ok then
        bins[entity] = nil
        print(('[whip_bins] no prompt on the bin at %.1f, %.1f: %s'):format(spot.x, spot.y, tostring(why)))
        return
    end
    -- a bin coming into view already open: its lid goes up (the map put it back shut)
    if bin.isOpen then drive(entity, true, true) end
end

local function binAt(b)
    for entity, bin in pairs(bins) do
        if near(bin.spot, b) then return entity end
    end
    return nil
end

RegisterNetEvent('whip_bins:client:lid', function(b, isOpen)
    if type(b) ~= 'table' or not b.id then return end
    if isOpen then open[b.id] = b else open[b.id] = nil end
    local e = binAt(b)
    if e then setState(e, isOpen) end
end)

-- ============================================================================================ loops

-- Looking for bins around the player, and letting go of the ones gone or left behind. Cheap on purpose: the object
-- pool (every object streamed in) is only gone through when a bin is near AND the player has moved since, or now and
-- then; on foot every 2.5 s, in a car every second.
CreateThread(function()
    local lastPos, lastAt = nil, -1e9
    while true do
        while not ready do Wait(500) end
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        for entity in pairs(spots) do
            if not DoesEntityExist(entity) then spots[entity] = nil end   -- streamed out: back on its spot next time
        end
        for entity in pairs(bins) do
            if not DoesEntityExist(entity) or not wanted[uhash(GetEntityModel(entity))]
                or #(GetEntityCoords(entity) - pos) > DROP then
                forget(entity)
            end
        end
        local any = false
        for _, m in ipairs(models) do
            if GetClosestObjectOfType(pos.x, pos.y, pos.z, RANGE, m, false, false, false) ~= 0 then any = true break end
        end
        local now = GetGameTimer()
        if any and (not lastPos or #(pos - lastPos) > RESCAN_MOVE or now - lastAt > RESCAN_MS) then
            lastPos, lastAt = pos, now
            for _, obj in ipairs(GetGamePool('CObject')) do
                local kind = not bins[obj] and wanted[uhash(GetEntityModel(obj))]
                if kind and #(GetEntityCoords(obj) - pos) <= RANGE then
                    track(obj, kind)
                end
            end
        elseif not any then
            lastPos = nil   -- no bin near: the next one found is gone through at once
        end
        Wait(GetEntitySpeed(ped) > FAST and SCAN_FAST_MS or SCAN_MS)
    end
end)

-- A settled lid the wrong way for a while (a hard knock shut it, or popped it open) is put the way the server says.
-- Only lids that CAN be wrong are looked at: open ones, and shut ones whose bin was just knocked about. A shut lid on
-- a bin nobody touched stays shut, so the many shut bins around cost one speed check each. (A lid just told to move is
-- watched for a while too, in case the move didn't get there.)
CreateThread(function()
    while true do
        if next(bins) then
            local pos = GetEntityCoords(PlayerPedId())
            local now = GetGameTimer()
            for entity, bin in pairs(bins) do
                if DoesEntityExist(entity) then
                    if GetEntitySpeed(entity) > 0.05 then bin.touched = now end
                    if bin.isOpen or bin.stashShown then syncStash(entity, bin) end
                    local touched = bin.touched and now - bin.touched < L.touchedMs
                    if (bin.isOpen or touched or bin.wrongSince or now < (bin.watchUntil or 0)) and not moving[entity]
                        and #(GetEntityCoords(entity) - pos) < CHECK_RANGE then
                        local kind = bin.kind
                        if not kind.physics or (bin.clip and GetEntityBoneIndexByName(entity, L.bone) == -1) then
                            -- the clip moves the lid: one knocked off it (a kick) gets it back
                            if bin.isOpen and HasAnimDictLoaded(kind.dict) and not IsEntityPlayingAnim(entity, kind.dict, 'open', 3) then
                                playClip(entity, kind, true, true)
                            end
                        elseif not bin.clip or touched then
                            -- (a lid held by the clip is left to it, unless the bin was just touched: then the physics shows)
                            local bone = GetEntityBoneIndexByName(entity, L.bone)
                            local th = bone ~= -1 and lidAngle(entity, bone) or 0.0
                            local wrong = (bin.isOpen and th > L.openRest and not bin.holding)
                                or (not bin.isOpen and th < L.shutAbove)
                            if not wrong or GetEntitySpeed(entity) > 0.05 then
                                bin.wrongSince = nil
                            elseif not bin.wrongSince then
                                bin.wrongSince = now
                            elseif now - bin.wrongSince >= L.fixAfterMs and now - (bin.fixedAt or -1e9) >= L.refixMs then
                                -- (not more often than refixMs: a lid that can't get there - wedged - isn't pushed on and on)
                                bin.wrongSince = nil
                                bin.fixedAt = now
                                drive(entity, bin.isOpen)
                            end
                        end
                    end
                end
            end
        end
        Wait(CHECK_MS)
    end
end)

Whip.register(function()
    -- whip_core forgot our prompts if it restarted: start over (the scan adds them back)
    for entity in pairs(bins) do bins[entity] = nil end
    ready = true

    -- The lids already open when this game started the resource (joined later, or restarted).
    CreateThread(function()
        local list = exports.whip_core:Callback('whip_bins:list')
        if type(list) ~= 'table' then return end
        for _, b in ipairs(list) do
            open[b.id] = b
            local e = binAt(b)
            if e then setState(e, true, true) end
        end
    end)
end)

-- Stopping the resource takes the clips off (those lids drop back shut; physics-moved lids stay as they are).
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for entity, bin in pairs(bins) do
        if bin.clip and DoesEntityExist(entity) then
            StopEntityAnim(entity, 'open', bin.kind.dict, 0.0)
            StopEntityAnim(entity, 'close', bin.kind.dict, 0.0)
        end
    end
end)
