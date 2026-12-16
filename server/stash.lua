Stash = {}

local KIND = 'whip_bin'
local CELL = 10.0
local stashes = {}
local cells = {}
local viewers = {}
local dbReady = false
local PRUNE_MS = 10 * 60000

local function cellKey(cx, cy) return ('%d:%d'):format(cx, cy) end

local function index(s)
    local c = cellKey(math.floor(s.x / CELL), math.floor(s.y / CELL))
    cells[c] = cells[c] or {}
    table.insert(cells[c], s.key)
end

local function find(x, y, z)
    local far = Config.SameBin * Config.SameBin
    local cx, cy = math.floor(x / CELL), math.floor(y / CELL)
    for dx = -1, 1 do
        for dy = -1, 1 do
            for _, key in ipairs(cells[cellKey(cx + dx, cy + dy)] or {}) do
                local s = stashes[key]
                if s and (s.x - x) ^ 2 + (s.y - y) ^ 2 + (s.z - z) ^ 2 <= far then return s end
            end
        end
    end
    return nil
end

local function cfgOf(s) return (s and Config.Stash[s.model]) or {} end

local function lastUsed(s)
    local n = 0
    for slot in pairs(s.slots) do if slot > n then n = slot end end
    return n
end

local function slotNum(slot) return math.tointeger(tonumber(slot)) end

local kind = {
    resolve = function(key)
        local s = type(key) == 'table' and stashes[tostring(key.id)]
        return (s and s.loaded) and { id = s.key } or nil
    end,
    instanceId = function(_, h) return KIND .. ':' .. h.id end,
    label      = function(_, h) return tostring(cfgOf(stashes[h.id]).label or 'Bin') end,
    slots      = function(h)
        local s = stashes[h.id]
        if not s then return 1 end
        return math.max(math.floor(tonumber(cfgOf(s).slots) or 10), lastUsed(s), 1)
    end,
    maxWeight  = function(h) return tonumber(cfgOf(stashes[h.id]).maxWeight) or 25.0 end,
    get = function(h, slot)
        local s = stashes[h.id]
        local d = s and s.slots[slotNum(slot)]
        if not d then return nil end
        return { item = d.item, amount = d.amount, metadata = d.metadata }
    end,
    set = function(h, slot, item, amount, metadata)
        local s, n = stashes[h.id], slotNum(slot)
        if not s or not n or n < 1 then return false end
        s.slots[n] = { item = item, amount = amount or 1, metadata = metadata or {} }
        s.touched = GetGameTimer()
        return true
    end,
    clear = function(h, slot)
        local s, n = stashes[h.id], slotNum(slot)
        if not s or not n then return false end
        s.slots[n] = nil
        s.touched = GetGameTimer()
        return true
    end,
    durability = 'writeBehind',
    persist = function(h)
        local s = stashes[h.id]
        if not s then return {} end
        if not dbReady then return nil end
        local q = { { query = 'DELETE FROM `whip_bins_items` WHERE `spot` = ?', values = { s.key } } }
        local any = false
        for slot, d in pairs(s.slots) do
            any = true
            q[#q + 1] = {
                query  = 'INSERT INTO `whip_bins_items` (`spot`, `slot`, `item`, `amount`, `metadata`) VALUES (?, ?, ?, ?, ?)',
                values = { s.key, slot, d.item, d.amount or 1, json.encode(d.metadata or {}) },
            }
        end
        if any then
            table.insert(q, 1, {
                query  = 'INSERT INTO `whip_bins_stashes` (`spot`, `model`, `x`, `y`, `z`) VALUES (?, ?, ?, ?, ?)'
                    .. ' ON DUPLICATE KEY UPDATE `model` = VALUES(`model`)',
                values = { s.key, s.model, s.x, s.y, s.z },
            })
        else
            q[#q + 1] = { query = 'DELETE FROM `whip_bins_stashes` WHERE `spot` = ?', values = { s.key } }
        end
        s.saved = any
        return q
    end,
}

local function load(s)
    if s.loaded then return true end
    local giveUp = GetGameTimer() + 5000
    while s.loading and GetGameTimer() < giveUp do Wait(50) end
    if s.loaded then return true end
    if not s.saved then s.loaded = true return true end
    s.loading = true
    local ok, rows = pcall(MySQL.query.await,
        'SELECT `slot`, `item`, `amount`, `metadata` FROM `whip_bins_items` WHERE `spot` = ?', { s.key })
    s.loading = nil
    if not ok or type(rows) ~= 'table' then return false end
    for _, r in ipairs(rows) do
        local n = slotNum(r.slot)
        if n then
            local meta = type(r.metadata) == 'string' and r.metadata ~= '' and json.decode(r.metadata) or nil
            s.slots[n] = { item = r.item, amount = tonumber(r.amount) or 1, metadata = type(meta) == 'table' and meta or {} }
        end
    end
    s.loaded = true
    return true
end

function Stash.open(source, x, y, z, model, now)
    if not dbReady then return false, 'The bins are not ready yet, try again in a moment' end
    local s = find(x, y, z)
    if not s then
        local key = ('%d_%d_%d'):format(math.floor(x * 10 + 0.5), math.floor(y * 10 + 0.5), math.floor(z * 10 + 0.5))
        s = stashes[key]
        if not s then
            s = { key = key, model = model, x = x, y = y, z = z, slots = {}, loaded = true }
            stashes[key] = s
            index(s)
        end
    end
    if cfgOf(s).enabled == false then return false, 'There is nothing to search in here' end
    if not load(s) then return false, 'Could not look inside, try again' end
    local ok, why = Whip.core:OpenStore(source, { kind = KIND, id = s.key },
        { coords = now or vector3(s.x, s.y, s.z), range = Config.Reach + 2.5 })
    if not ok then return false, why end
    viewers[s.key] = viewers[s.key] or {}
    viewers[s.key][source] = true
    s.touched = GetGameTimer()
    return true
end

Stash.KIND = KIND

function Stash.labelOf(s) return tostring(cfgOf(s).label or 'Bin') end

function Stash.summary()
    local counts = {}
    local ok, rows = pcall(MySQL.query.await, 'SELECT `spot`, COUNT(*) AS `n` FROM `whip_bins_items` GROUP BY `spot`')
    if ok and type(rows) == 'table' then
        for _, r in ipairs(rows) do counts[tostring(r.spot)] = tonumber(r.n) or 0 end
    end
    local list = {}
    for key, s in pairs(stashes) do
        local n = 0
        if s.loaded then
            for _ in pairs(s.slots) do n = n + 1 end
        else
            n = counts[key] or 0
        end
        if n > 0 then
            list[#list + 1] = { key = key, model = s.model, label = Stash.labelOf(s), x = s.x, y = s.y, z = s.z, items = n }
        end
    end
    return list
end

function Stash.contents(key)
    local s = stashes[key]
    if not s then return false, 'That bin is gone' end
    if not load(s) then return false, 'Could not read that bin, try again' end
    s.touched = GetGameTimer()
    return s
end

local function prune()
    local now = GetGameTimer()
    for key, s in pairs(stashes) do
        if s.loaded and not s.saved and not s.loading and next(s.slots) == nil and not viewers[key]
            and now - (s.touched or 0) > PRUNE_MS then
            stashes[key] = nil
            local c = cells[cellKey(math.floor(s.x / CELL), math.floor(s.y / CELL))]
            for i = #(c or {}), 1, -1 do
                if c[i] == key then table.remove(c, i) end
            end
        end
    end
end

CreateThread(function()
    while true do
        Wait(PRUNE_MS)
        prune()
    end
end)

function Stash.closeAt(x, y, z)
    local s = find(x, y, z)
    local list = s and viewers[s.key]
    if not list then return end
    local admins = {}
    for src, how in pairs(list) do
        if how == 'admin' then admins[src] = how end
    end
    viewers[s.key] = next(admins) and admins or nil
    CreateThread(function()
        for src, how in pairs(list) do
            if how ~= 'admin' then Whip.core:CloseStore(src, { kind = KIND, id = s.key }) end
        end
    end)
end

function Stash.watch(key, src)
    viewers[key] = viewers[key] or {}
    if not viewers[key][src] then viewers[key][src] = 'admin' end
end

AddEventHandler('playerDropped', function()
    local src = source
    for key, list in pairs(viewers) do
        list[src] = nil
        if next(list) == nil then viewers[key] = nil end
    end
end)

Whip.register(function()
    local ok, why = Whip.core:RegisterStoreKind(KIND, kind)
    if not ok then print(('[whip_bins] the bins\' stash could not be set up: %s'):format(tostring(why))) end
    if dbReady then return end
    CreateThread(function()
        local made, err = Whip.core:EnsureTable('whip_bins_stashes', [[CREATE TABLE IF NOT EXISTS `whip_bins_stashes` (
            `spot` VARCHAR(40) NOT NULL,
            `model` VARCHAR(40) NOT NULL,
            `x` DOUBLE NOT NULL, `y` DOUBLE NOT NULL, `z` DOUBLE NOT NULL,
            `updatedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`spot`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
        if made then
            made, err = Whip.core:EnsureTable('whip_bins_items', [[CREATE TABLE IF NOT EXISTS `whip_bins_items` (
                `spot` VARCHAR(40) NOT NULL,
                `slot` SMALLINT UNSIGNED NOT NULL,
                `item` VARCHAR(100) NOT NULL,
                `amount` INT UNSIGNED NOT NULL DEFAULT 1,
                `metadata` LONGTEXT NOT NULL,
                PRIMARY KEY (`spot`, `slot`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
        end
        if not made then
            print(('[whip_bins] the bins\' stash tables could not be made: %s'):format(tostring(err)))
            return
        end
        local okRead, rows = pcall(MySQL.query.await, 'SELECT `spot`, `model`, `x`, `y`, `z` FROM `whip_bins_stashes`')
        if not okRead or type(rows) ~= 'table' then
            print(('[whip_bins] the bins\' stashes could not be read: %s'):format(tostring(rows)))
            return
        end
        for _, r in ipairs(rows) do
            if not stashes[r.spot] then
                local s = { key = r.spot, model = r.model, x = tonumber(r.x), y = tonumber(r.y), z = tonumber(r.z),
                            slots = {}, saved = true }
                stashes[s.key] = s
                index(s)
            end
        end
        dbReady = true
    end)
end)
