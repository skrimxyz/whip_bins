local ACE = 'whip.devtools'

local function store(key, slot) return { kind = Stash.KIND, id = key, slot = slot } end

local function itemLabel(item)
    local def = exports.whip_core:GetItemDef(item)
    return def and (def.name or def.label) or item
end

Whip.register(function()
    Whip.core:SecureCallback('whip_bins:admin:list', {
        ace       = ACE,
        rateLimit = 500,
        burst     = 3,
    }, function()
        return Stash.summary()
    end)

    Whip.core:SecureCallback('whip_bins:admin:items', {
        ace       = ACE,
        rateLimit = 250,
        burst     = 4,
        params    = { { 'key', 'key', 40 } },
    }, function(source, player, key)
        local s, why = Stash.contents(key)
        if not s then return { error = why } end
        local read, err = exports.whip_core:StoreRead(store(key))
        if not read then return { error = err or 'Could not read that bin' } end
        local items = {}
        for slot, it in pairs(read.items or {}) do
            items[#items + 1] = { slot = tonumber(slot), item = it.item, label = itemLabel(it.item), amount = it.amount }
        end
        table.sort(items, function(a, b) return a.slot < b.slot end)
        return {
            key = key, model = s.model, label = Stash.labelOf(s), x = s.x, y = s.y, z = s.z,
            weight = tonumber(read.weight) or 0, maxWeight = tonumber(read.maxWeight) or 0, items = items,
        }
    end)

    Whip.core:SecureCallback('whip_bins:admin:delete', {
        ace       = ACE,
        rateLimit = 200,
        burst     = 4,
        params    = { { 'key', 'key', 40 }, { 'slot', 'id', 1, 2000 }, { 'item', 'string', 100 } },
    }, function(source, player, key, slot, item)
        local s, why = Stash.contents(key)
        if not s then return false, why end
        local taken, err = exports.whip_core:StoreTake(store(key, slot), false,
            { item = item, reason = 'removed from a bin by an admin' })
        if not taken then return false, err or 'Could not delete that' end
        exports.whip_core:LogActivity(source, 'bin_item_removed',
            { detail = ('%s x%d from bin %s'):format(taken.item, taken.amount or 1, key) })
        return true
    end)

    Whip.core:SecureCallback('whip_bins:admin:empty', {
        ace       = ACE,
        rateLimit = 1000,
        burst     = 2,
        params    = { { 'key', 'key', 40 } },
    }, function(source, player, key)
        local s, why = Stash.contents(key)
        if not s then return false, why end
        local slots = {}
        for slot in pairs(s.slots) do slots[#slots + 1] = slot end
        local removed, failed = 0, nil
        for _, slot in ipairs(slots) do
            local taken, err = exports.whip_core:StoreTake(store(key, slot), false, { reason = 'bin emptied by an admin' })
            if taken then removed = removed + 1 else failed = err end
        end
        exports.whip_core:LogActivity(source, 'bin_emptied', { detail = ('%d stacks from bin %s'):format(removed, key) })
        if failed then return false, ('Removed %d, some stayed: %s'):format(removed, tostring(failed)) end
        return true
    end)

    Whip.core:SecureCallback('whip_bins:admin:open', {
        ace       = ACE,
        rateLimit = 1000,
        burst     = 2,
        params    = { { 'key', 'key', 40 } },
    }, function(source, player, key)
        local s, why = Stash.contents(key)
        if not s then return false, why end
        local ok, err = exports.whip_core:OpenStore(source, store(key), {})
        if not ok then return false, err or 'Could not open it' end
        Stash.watch(key, source)
        return true
    end)
end)
