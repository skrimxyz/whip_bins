-- Server: which bins have their lid open, and the events that change it or look inside. Nothing here is saved: a
-- restart shuts every lid (what is inside is server/stash.lua's, kept in the database).
--
-- A bin is named by its SPOT, where it stood when the player's game first saw it ({ id, x, y, z }). The server can't
-- see map props, so it trusts a spot only within reach of where the player stands (near, on where the bin stands now)
-- and within Config.MaxDrift of that. A modified client could still name a spot where no bin stands, near itself:
-- that gets it a lid nobody else sees and a stash there, nothing it couldn't get from a real bin next to it.

local open = {}       -- [id] = { id, x, y, z }
local order = {}      -- ids, oldest first (Config.MaxOpen)
local nextId = 0
local recent = {}     -- { x, y, z, at }: bins whose lid moved in the last Config.LidLockMs

local function dropFromOrder(id)
    for i = #order, 1, -1 do
        if order[i] == id then table.remove(order, i) return end
    end
end

local function shut(id)
    local b = open[id]
    if not b then return end
    open[id] = nil
    dropFromOrder(id)
    TriggerClientEvent('whip_bins:client:lid', -1, b, false)
    Stash.closeAt(b.x, b.y, b.z)   -- a shut lid: nobody is looking inside any more
end

--- True if the bin at this spot had its lid moved too recently (then the press is ignored); else marks it moved now.
local function locked(x, y, z)
    local now, far = GetGameTimer(), Config.SameBin * Config.SameBin
    for i = #recent, 1, -1 do
        local r = recent[i]
        if now - r.at >= Config.LidLockMs then
            table.remove(recent, i)
        else
            local dx, dy, dz = r.x - x, r.y - y, r.z - z
            if dx * dx + dy * dy + dz * dz <= far then return true end
        end
    end
    recent[#recent + 1] = { x = x, y = y, z = z, at = now }
    return false
end

--- The open bin at this spot, if any.
local function openNear(x, y, z)
    local best, bestD = nil, Config.SameBin * Config.SameBin
    for id, b in pairs(open) do
        local dx, dy, dz = b.x - x, b.y - y, b.z - z
        local d = dx * dx + dy * dy + dz * dz
        if d <= bestD then best, bestD = id, d end
    end
    return best
end

--- Is where the bin stands now (cx, cy, cz) near enough its spot to be that bin? A car can shove a bin a long way,
--- but not across the map: a farther claim is refused (it would reach a bin's lid and stash from afar).
local function nearSpot(x, y, z, cx, cy, cz)
    return (cx - x) ^ 2 + (cy - y) ^ 2 + (cz - z) ^ 2 <= Config.MaxDrift * Config.MaxDrift
end

Whip.register(function()
    -- The player names the bin by its spot (where it stood when their game first saw it: its name here and in the
    -- stash) and says which way the lid should go, and where the bin stands now (a car may have shoved it far off its
    -- spot): near holds them to where it stands, and that may be at most Config.MaxDrift from the spot.
    Whip.core:SecureEvent('whip_bins:lid', {
        rateLimit = 600,
        burst     = 2,
        params    = {
            { 'x', 'number', -20000, 20000 },
            { 'y', 'number', -20000, 20000 },
            { 'z', 'number', -1000, 3000 },
            { 'opening', 'bool' },
            { 'cx', 'number', -20000, 20000 },
            { 'cy', 'number', -20000, 20000 },
            { 'cz', 'number', -1000, 3000 },
        },
        near = {
            at      = function(_, _, _, _, _, _, cx, cy, cz) return vector3(cx, cy, cz) end,
            range   = function() return Config.Reach + 2.5 end,   -- where the bin stands now
            message = 'Walk up to the bin',
        },
    }, function(source, player, x, y, z, opening, cx, cy, cz)
        if not nearSpot(x, y, z, cx, cy, cz) then return false, 'Walk up to the bin' end
        local here = openNear(x, y, z)
        if not opening then
            if here and not locked(x, y, z) then shut(here) end
            return
        end
        if here then return end   -- already open (someone was quicker)
        if locked(x, y, z) then return end   -- its lid is still moving

        nextId = nextId + 1
        local b = { id = nextId, x = x, y = y, z = z }
        open[b.id] = b
        order[#order + 1] = b.id
        while #order > Config.MaxOpen do shut(order[1]) end
        TriggerClientEvent('whip_bins:client:lid', -1, b, true)
    end)

    -- "Look inside" an open bin: its stash on the player's screen (server/stash.lua). The model only says how big a
    -- bin seen the first time is (Config.Stash); a closed lid opens nothing.
    local modelNames = {}
    for m in pairs(Config.Models) do modelNames[#modelNames + 1] = m end
    Whip.core:SecureEvent('whip_bins:stash', {
        rateLimit = 1000,
        burst     = 2,
        params    = {
            { 'x', 'number', -20000, 20000 },
            { 'y', 'number', -20000, 20000 },
            { 'z', 'number', -1000, 3000 },
            { 'model', 'enum', modelNames },
            { 'cx', 'number', -20000, 20000 },
            { 'cy', 'number', -20000, 20000 },
            { 'cz', 'number', -1000, 3000 },
        },
        near = {
            at      = function(_, _, _, _, _, _, cx, cy, cz) return vector3(cx, cy, cz) end,
            range   = function() return Config.Reach + 2.5 end,
            message = 'Walk up to the bin',
        },
    }, function(source, player, x, y, z, model, cx, cy, cz)
        if not nearSpot(x, y, z, cx, cy, cz) then return false, 'Walk up to the bin' end
        if not openNear(x, y, z) then return false, 'Open the lid first' end
        local ok, why = Stash.open(source, x, y, z, model, vector3(cx, cy, cz))
        if not ok then return false, why end
    end)

    -- A player whose game just started this resource asks which lids are open (before a character too).
    Whip.core:SecureCallback('whip_bins:list', {
        rateLimit     = 2000,
        burst         = 2,
        requirePlayer = false,
    }, function()
        local list = {}
        for _, id in ipairs(order) do list[#list + 1] = open[id] end
        return list
    end)
end)

Whip.sayStarted()
