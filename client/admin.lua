local PAGE = 'bins'
local view = { level = 'list', list = nil, stash = nil, key = nil, busy = false, note = nil, confirm = nil }

local function refresh() Whip.core:RefreshDevPage(PAGE) end

local function plural(n, word) return ('%d %s%s'):format(n, word, n == 1 and '' or 's') end

local function loadList()
    view.busy = true
    CreateThread(function()
        local list, why = exports.whip_core:Callback('whip_bins:admin:list')
        view.busy = false
        if type(list) == 'table' then
            local me = GetEntityCoords(PlayerPedId())
            for _, b in ipairs(list) do b.dist = #(me - vector3(b.x, b.y, b.z)) end
            table.sort(list, function(a, b) return a.dist < b.dist end)
            view.list, view.note = list, nil
        else
            view.note = tostring(why or 'Could not load the bins')
        end
        refresh()
    end)
end

local function loadStash(key)
    view.busy = true
    CreateThread(function()
        local data, why = exports.whip_core:Callback('whip_bins:admin:items', key)
        view.busy = false
        if type(data) == 'table' and not data.error then
            view.stash, view.note = data, nil
        else
            view.stash = nil
            view.note = tostring(type(data) == 'table' and data.error or why or 'Could not read that bin')
        end
        refresh()
    end)
end

local function act(name, key, ...)
    view.busy = true
    view.confirm = nil
    local args = { ... }
    CreateThread(function()
        local ok, why = exports.whip_core:Callback(name, key, table.unpack(args))
        view.busy = false
        if ok ~= true then
            Whip.core:Notify(tostring(why or 'That did not work'), 'error')
        end
        loadStash(key)
    end)
end

local function teleport(b)
    local ped = PlayerPedId()
    RequestCollisionAtCoord(b.x, b.y, b.z)
    local ok, safe = GetSafeCoordForPed(b.x, b.y, b.z + 1.0, true, 16)
    if ok then
        SetEntityCoords(ped, safe.x, safe.y, safe.z, false, false, false, false)
    else
        SetEntityCoords(ped, b.x + 1.2, b.y, b.z + 1.0, false, false, false, false)
    end
end

local function listRows()
    local rows = { { id = 'reload', label = 'Refresh', desc = 'Reads the bins again' } }
    local list = view.list or {}
    rows[#rows + 1] = { sep = ('Bins with something inside (%d)'):format(#list) }
    if view.busy and not view.list then
        rows[#rows + 1] = { label = 'Loading...', kind = 'note' }
    elseif view.note then
        rows[#rows + 1] = { label = view.note, kind = 'note' }
    elseif #list == 0 then
        rows[#rows + 1] = { label = 'No bin has anything inside', kind = 'note' }
    end
    for _, b in ipairs(list) do
        rows[#rows + 1] = {
            id = 'bin:' .. b.key, kind = 'open', icon = 'bin',
            label = ('%s · %s · %.0f m'):format(b.label, plural(b.items, 'item'), b.dist or 0),
            desc = ('%s at %.1f, %.1f, %.1f'):format(b.model, b.x, b.y, b.z),
        }
    end
    return { rows = rows }
end

local function stashRows()
    local s = view.stash
    if not s then
        return { title = 'Bin', back = 'Bins', rows = {
            { label = view.busy and 'Loading...' or (view.note or 'That bin is gone'), kind = 'note' },
        } }
    end
    local rows = {
        { id = 'open', label = 'Open the stash', icon = 'stash', close = true,
          desc = 'Opens it on your screen from here, to move items in or out' },
        { id = 'tp', label = 'Teleport there', close = true, desc = ('%.1f, %.1f, %.1f'):format(s.x, s.y, s.z) },
        { sep = ('Items (%d)'):format(#s.items) },
    }
    if #s.items == 0 then rows[#rows + 1] = { label = 'Empty', kind = 'note' } end
    for _, it in ipairs(s.items) do
        local asking = view.confirm == it.slot
        rows[#rows + 1] = {
            id = 'item:' .. it.slot,
            label = asking and ('Press again to delete %s x%d'):format(it.label, it.amount)
                or ('%s x%d'):format(it.label, it.amount),
            desc = ('Slot %d · %s · Enter deletes it'):format(it.slot, it.item),
        }
    end
    if #s.items > 0 then
        rows[#rows + 1] = { sep = 'Bin' }
        rows[#rows + 1] = {
            id = 'empty',
            label = view.confirm == 'all' and 'Press again to empty the bin' or 'Empty the bin',
            desc = 'Deletes everything inside',
        }
    end
    return {
        title = ('%s · %.1f / %.0f kg'):format(s.label, s.weight, s.maxWeight),
        back = 'Bins',
        rows = rows,
    }
end

local function onSelect(id)
    id = tostring(id)
    if view.busy then return end
    if view.level == 'list' then
        if id == 'reload' then
            loadList()
        elseif id:sub(1, 4) == 'bin:' then
            view.level, view.key, view.stash, view.confirm, view.note = 'stash', id:sub(5), nil, nil, nil
            loadStash(view.key)
        end
        return
    end
    local s = view.stash
    if not s then return end
    if id == 'open' then
        view.confirm = nil
        CreateThread(function()
            local ok, why = exports.whip_core:Callback('whip_bins:admin:open', s.key)
            if ok ~= true then Whip.core:Notify(tostring(why or 'Could not open it'), 'error') end
        end)
    elseif id == 'tp' then
        view.confirm = nil
        teleport(s)
    elseif id == 'empty' then
        if view.confirm == 'all' then act('whip_bins:admin:empty', s.key) else view.confirm = 'all' end
    elseif id:sub(1, 5) == 'item:' then
        local slot = tonumber(id:sub(6))
        local it
        for _, x in ipairs(s.items) do if x.slot == slot then it = x break end end
        if not it then return end
        if view.confirm == slot then act('whip_bins:admin:delete', s.key, slot, it.item) else view.confirm = slot end
    end
end

Whip.register(function()
    Whip.core:RegisterDevPage(PAGE, {
        label = 'Bins',
        desc = 'Every bin with something inside: see, open or delete what is in it',
        rows = function()
            if view.level == 'stash' then return stashRows() end
            return listRows()
        end,
        onSelect = onSelect,
        onBack = function()
            view.level, view.stash, view.key, view.confirm, view.note = 'list', nil, nil, nil, nil
            loadList()
        end,
        onOpen = function()
            view.confirm = nil
            if view.level == 'stash' and view.key then loadStash(view.key) else loadList() end
        end,
    })
end)
