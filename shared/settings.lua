-- whip_bins: the settings page in /whip -> Settings -> Bins. config.lua holds the defaults; what an admin saves wins,
-- is written into Config on both sides and counts at once (a stash already open shows the new size when opened again).

local function stashCard(model, label)
    return {
        key = 'Stash.' .. model, type = 'record', label = label,
        help = 'The stash inside this model, searched with "Look inside" while its lid is open. Each bin of this model has its own contents, kept after a restart. Lowering the slots never hides what is already inside: a bin keeps as many slots as its last used one until it is emptied. Lowering the weight takes nothing out, but nothing more goes in.',
        fields = {
            { key = 'enabled', type = 'bool', label = 'Can be searched' },
            { key = 'label', type = 'string', maxLen = 24, label = 'Name on the panel' },
            { key = 'slots', type = 'int', min = 1, max = 200, unit = 'slots', label = 'Slots' },
            { key = 'maxWeight', type = 'number', min = 1, max = 2000, step = 1, unit = 'kg', label = 'Weight limit' },
        },
    }
end

Whip.configPage({
    label = 'Bins',
    groups = {
        { label = 'What is inside', settings = {
            stashCard('prop_bin_08a', 'Street bin (prop_bin_08a)'),
            stashCard('prop_dumpster_01a', 'Dumpster (prop_dumpster_01a)'),
            stashCard('prop_dumpster_02a', 'Dumpster (prop_dumpster_02a)'),
            stashCard('prop_dumpster_02b', 'Dumpster (prop_dumpster_02b)'),
        } },
    },
})
