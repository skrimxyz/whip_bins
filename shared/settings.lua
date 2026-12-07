local function stashCard(model, label)
    return {
        key = 'Stash.' .. model, type = 'record', label = label,
        help = 'Searched with "Look inside" while the lid is open. Lowering the slots or weight never removes what is inside.',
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
