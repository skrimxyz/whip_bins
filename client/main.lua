local L = Config.Lid
local SCAN_MS = 2500
local SCAN_FAST_MS = 1000
local FAST = 8.0
local RESCAN_MOVE = 5.0
local RESCAN_MS = 10000
local CHECK_MS = 500
local RANGE = 30.0
local DROP = RANGE + 10.0
local CHECK_RANGE = 25.0
local G = 9.81

local open = {}
local bins = {}
local spots = {}
local moving = {}
local wanted = {}
local modelName = {}
local models = {}
local ready = false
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

local boneRot = GetEntityBoneObjectRotation or GetEntityBoneRotationLocal

local function asAngle(r)
    local a = (math.abs(r.y) > 90.0) and (180.0 - r.x) or r.x
    return ((a + 330.0) % 360.0) - 330.0
end

local function lidAngle(entity, bone)
    return asAngle(boneRot(entity, bone))
end

local function smooth(u) return u * u * (3.0 - 2.0 * u) end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function lidPoint(th)
    local t = math.rad(th)
    local h = L.hinge
    return vector3(h.x, h.y - L.reach * math.cos(t), h.z - L.reach * math.sin(t)),
           vector3(0.0, math.sin(t), -math.cos(t))
end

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

local rouseFails = 0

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
            if GetGameTimer() - since >= 300 then return GetEntityBoneIndexByName(entity, L.bone) end
        else
            since = nil
        end
    end
    rouseFails = rouseFails + 1
    return -1
end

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

local drive
function drive(entity, opening, snap)
    local me = {}
    moving[entity] = me
    local kind = bins[entity] and bins[entity].kind or Config.Kinds.bin
    if not kind.physics then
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
            moving[entity] = nil
            if bin then bin.clip = true playClip(entity, kind, bin.isOpen, snap) else playClip(entity, kind, opening, snap) end
            return
        end
        if bin and bin.clip and not opening and not (bin.touched and GetGameTimer() - bin.touched < L.touchedMs) then
            moving[entity] = nil
            bin.clip = nil
            playClip(entity, kind, false, snap)
            return
        end
        local from = lidAngle(entity, bone)

        if (opening and from <= L.openRest) or (not opening and from >= L.shutAbove) then
            if moving[entity] == me then moving[entity] = nil end
            return
        end
        local start = GetGameTimer()
        local began, stirred = start, false
        local stuckSince = nil

        wake(entity)
        local lift = opening and L.openLift or L.closeLift
        local prev, prevAt = from, start
        local lifting = opening and from > lift or (not opening and from < lift)
        local aim = lift + (opening and -20.0 or 20.0)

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
                        b.clip = nil
                        StopEntityAnim(entity, 'open', kind.dict, 0.0)
                    end
                else
                    start = now - 100
                end
            end
            local dt = math.max(now - prevAt, 1) / 1000.0
            local w = math.rad(th - prev) / dt
            prev, prevAt = th, now

            local torque = 0.0
            if lifting then
                if (opening and th <= lift) or (not opening and th >= lift) then
                    lifting = false
                else
                    local target = from + (aim - from) * smooth(math.min(1.0, (now - start) / liftMs))
                    torque = L.stiffness * math.rad(target - th) - L.damping * w
                        - L.mass * G * L.reach * math.cos(math.rad(th))

                    if stirred and now - start > 250 and math.abs(w) < 0.4 and math.abs(target - th) > 8.0 then
                        stuckSince = stuckSince or now
                    else
                        stuckSince = nil
                    end
                    if stuckSince and now - stuckSince >= L.blockedMs then
                        if opening and th > L.openRest then
                            local b = bins[entity]
                            if b then b.hold = true end
                            if moving[entity] == me then moving[entity] = nil end
                            holdUp(entity)
                            return
                        end
                        break
                    end
                end
            end
            if not lifting then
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

local LID_OPTION = { id = 'lid' }

local function wantsStash(entity, bin)
    local s = Config.Stash[bin.model]
    return bin.isOpen and not moving[entity] and GetGameTimer() >= (bin.lockedUntil or 0)
        and s ~= nil and s.enabled ~= false
end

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
                local at = GetEntityCoords(entity)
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

local function setState(entity, isOpen, snap)
    local bin = bins[entity]
    if not bin or bin.isOpen == isOpen then return end
    bin.isOpen = isOpen
    bin.wrongSince = nil
    bin.hold = nil
    bin.watchUntil = GetGameTimer() + L.giveUpMs + L.fixAfterMs + 2000
    bin.lockedUntil = GetGameTimer() + Config.LidLockMs
    relabel(bin)
    if not isOpen then
        syncStash(entity, bin)
    else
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
        canInteract = function()
            local b = bins[entity]
            return b ~= nil and not moving[entity] and GetGameTimer() >= (b.lockedUntil or 0)
        end,
        onSelect = function()
            local b = bins[entity]
            if not b then return end

            local t = GetGameTimer()
            if moving[entity] or t < (b.lockedUntil or 0) then return end
            b.lockedUntil = t + Config.LidLockMs
            local at = GetEntityCoords(entity)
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

CreateThread(function()
    local lastPos, lastAt = nil, -1e9
    while true do
        while not ready do Wait(500) end
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        for entity in pairs(spots) do
            if not DoesEntityExist(entity) then spots[entity] = nil end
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
            lastPos = nil
        end
        Wait(GetEntitySpeed(ped) > FAST and SCAN_FAST_MS or SCAN_MS)
    end
end)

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
                            if bin.isOpen and HasAnimDictLoaded(kind.dict) and not IsEntityPlayingAnim(entity, kind.dict, 'open', 3) then
                                playClip(entity, kind, true, true)
                            end
                        elseif not bin.clip or touched then
                            local bone = GetEntityBoneIndexByName(entity, L.bone)
                            local th = bone ~= -1 and lidAngle(entity, bone) or 0.0
                            local wrong = (bin.isOpen and th > L.openRest and not bin.holding)
                                or (not bin.isOpen and th < L.shutAbove)
                            if not wrong or GetEntitySpeed(entity) > 0.05 then
                                bin.wrongSince = nil
                            elseif not bin.wrongSince then
                                bin.wrongSince = now
                            elseif now - bin.wrongSince >= L.fixAfterMs and now - (bin.fixedAt or -1e9) >= L.refixMs then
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
    for entity in pairs(bins) do bins[entity] = nil end
    ready = true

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

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for entity, bin in pairs(bins) do
        if bin.clip and DoesEntityExist(entity) then
            StopEntityAnim(entity, 'open', bin.kind.dict, 0.0)
            StopEntityAnim(entity, 'close', bin.kind.dict, 0.0)
        end
    end
end)
