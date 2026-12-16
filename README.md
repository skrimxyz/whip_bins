# whip_bins

Street bins and dumpsters you can open, close and search, for the [WHIP](https://whipfx.net) FiveM framework.

![whip_bins preview](media/preview.webp)

- **Open / Close lid** on every `prop_bin_08a` street bin and every `prop_dumpster_01a`, `prop_dumpster_02a` and `prop_dumpster_02b` dumpster on the map.
- The lid swings open and shut smoothly, the same for every player, also for players who join later.
  - Street bins: moved by the game's own physics. Kicked or knocked over, an open bin stays open, and a bin is never frozen.
  - Dumpsters: moved by an animation clip.
- **Look inside**: an open bin is a stash of its own.
  - It is kept in the database, so it survives restarts.
  - Slots and weight limit are set per model in `/whip` → Settings → **Bins**.
- No spamming: the prompt hides while the lid moves, and the server holds each bin for 1.5 s after a change.
- A bin shoved away by a car can still be used where it stands (up to `Config.MaxDrift`, 40 m, from its spot).
- The dumpsters get new models: the map's own models, with their lid on a hinge bone and rubbish inside.
- Cheap on resources: about 0.00–0.01 ms in resmon when idle. Per-frame work runs only while a lid is moving.

## Requirements

- [whip_core](https://github.com/WHIPFX/whip_core) 1.6.2 or newer (tested on 1.6.3), with **the patches below**.
- oxmysql. Started before WHIP, as WHIP already needs.
- OneSync, as WHIP already needs.

## Install

1. Put the `whip_bins` folder in your `resources` folder.
2. Add it to `server.cfg` after WHIP's own resources:
   ```
   ensure whip_bins
   ```
3. Apply the whip_core patches below, then `restart whip_core` (this restarts whip_bins too).
4. The two database tables, `whip_bins_stashes` and `whip_bins_items`, are created by themselves on first start. There is no SQL to import.
5. Players who were already connected must **reconnect** once to load the new dumpster models (a restart is not enough for streamed models).

## whip_core patches (do these yourself)

whip_bins needs small changes inside whip_core. They are not in whip_bins, because they change whip_core's own files: apply them by hand.

**After a whip_core update:** check whether they are still there.
- An update overwrites them unless you merge it with your local changes.
- If WHIP fixes these upstream, you no longer need them.

### 1. Panel trigger per option (required)

**File:** `whip_core/client/interact.lua`, in `fireSelected`.

**Why:** the inventory remembers which panel a prompt opened, and on the next press of the same prompt it draws that panel at once, before the server answers. It remembers this per prompt, not per option. On a bin's prompt, after one "Look inside", pressing "Open lid" or "Close lid" would open the stash inventory again. With this patch it is remembered per option.

Find:

```lua
        -- Before the callback: opens the panel this interaction opened last time (client/inventory.lua).
        Inventory.notePanelTrigger(data.id)
```

Replace with:

```lua
        -- Before the callback: opens the panel this interaction opened last time (client/inventory.lua).
        -- Per option (LOCAL PATCH): a prompt whose options do different things (whip_bins: "Close lid" and "Look
        -- inside") must not draw the stash one option opened when another is pressed.
        Inventory.notePanelTrigger(opt and opt.id ~= nil and (data.id .. '#' .. tostring(opt.id)) or data.id)
```

### 2. Live weight bar for resource stashes (recommended)

**File:** `whip_core/server/events_inventory.lua`, in `StoreMoveSyncClients`, near the end.

**Why:** after a player moves an item, whip_core sends that player the stash's new weight only for its own containers and car boots. A resource's own stash kind, such as the bins, is left out. Without this patch, the weight bar of the player putting items in changes only when they close and reopen the bin. Other players looking in see it update at once either way.

Find:

```lua
        local toMover = (kindId == 'container' or (kindId == 'vehicle' and t.store.handle.storageType ~= 'key'))
            and not wholeFor[t.store.id]
```

Add right after it:

```lua
        -- A resource's own store kind (OpenStore: whip_bins' bins) too (LOCAL PATCH): without it the mover's weight bar
        -- only changed on reopening. It is never sent whole above, so a server-picked slot comes this way as well.
        if StoreKindOwners and StoreKindOwners[kindId] then toMover = true end
```

### 3. Bin icons (optional)

**File:** `whip_core/html/js/glyphs.js`.

**Why:** the prompt uses the icons `bin` (shown as "Close lid") and `bin_open` (shown as "Open lid"). Stock whip_core has neither. Without them the prompt shows WHIP's fallback icon; everything else works.

Add these two entries to the glyph list (for example right before the `camera:` entry):

```js
        // A STREET BIN, shut (lid, handle, two ribs) and with its lid up at the back (whip_bins).
        bin: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1"'
            + ' stroke-linecap="round" stroke-linejoin="round">'
            + '<path d="M9.6 6.4V5h4.8v1.4"/><path d="M4.8 9.2h14.4l-.9-2.8H5.7Z"/>'
            + '<path d="M6.4 9.2l1.1 10.6h9l1.1-10.6"/><path d="M10.4 12.4v4.6M13.6 12.4v4.6"/></svg>',
        bin_open: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1"'
            + ' stroke-linecap="round" stroke-linejoin="round">'
            + '<path d="M3.4 9.2h12.8"/><path d="M4.4 9.2l1.1 10.6h8.6l1.1-10.6"/><path d="M8.2 12.4v4.6M11.4 12.4v4.6"/>'
            + '<rect x="16.2" y="0.8" width="2.6" height="8.4" rx="1" transform="rotate(14 16.2 9.2)"/></svg>',
```

## Settings

**In game:** `/whip` → Settings → **Bins**. There is one card per model:

| Field | Meaning |
|---|---|
| Can be searched | Off: no "Look inside" on that model |
| Name on the panel | The title of the stash panel |
| Slots | How many slots each bin of that model has |
| Weight limit | kg it holds at most |

- **Lowering the slots** never hides what is already inside: a bin keeps as many slots as its last used one until it is emptied.
- **Lowering the weight limit** takes nothing out, but nothing more goes in.

**In `config.lua`** (defaults and tuning):

| Setting | Default | Meaning |
|---|---|---|
| `Config.Models` | 4 models | Which models get a lid, and their kind (`bin` = physics, `dumpster` = clip) |
| `Config.Kinds` | | Per kind: reach, prompt position (`promptOffset`, `promptHeading`), clip length |
| `Config.Stash` | bin 10 slots / 25 kg, dumpsters 30 / 150 | Stash defaults per model (the page above overrides them) |
| `Config.Reach` | 1.8 m | How close a player must stand; the server allows this + 2.5 m |
| `Config.LidLockMs` | 1500 ms | No new open/close on a bin for this long after a change |
| `Config.MaxDrift` | 40 m | How far a shoved bin may stand from its spot and still be used |
| `Config.MaxOpen` | 300 | At most this many lids open on the server; past it, the oldest shuts |
| `Config.Lid` | | The street bin lid's physics. Measured in game: leave as is unless you know why |

To move a prompt, look at a bin with developer mode on and run whip_core's `/promptoffset`. Put the numbers it prints into `promptOffset` and `promptHeading` of that kind.

## Staff

**`/w` → Bins** (needs the `whip.devtools` ace) lists every bin with something inside, nearest first.

- Open a bin to see what is in it, its weight and limit.
- Delete one stack, or empty the whole bin (press twice to confirm). Both are written to the Activity Log
  (`bin_item_removed`, `bin_emptied`).
- **Open the stash** to move items by hand, or **Teleport there**.

## How it works

- **Spots:** a bin is known by its **spot**, where it stood when a player's game first saw it. GTA puts a map bin back on that spot each time it streams in. The server keeps which spots have an open lid and tells every player. Lids are not saved: a server restart shuts them all, but what is inside stays.
- **Stashes:** each bin's stash is a store kind of whip_bins' own (`whip_bin`, through `RegisterStoreKind`). whip_core moves, weighs and syncs the items exactly as for its own containers.
  - Only bins with something inside are written to the database.
  - A bin's contents are read the first time someone looks inside.
  - Empty bins someone only looked into are let go from memory after 10 minutes.
- **Security:** the client sends only positions. The server checks:
  - the distance to where the bin stands now, and that this is within `Config.MaxDrift` of its spot;
  - the rate limits;
  - that the lid is open before "Look inside".

  The server cannot see map props. So a modified client could name a spot where no bin stands, next to itself, and get a lid nobody else sees and a stash there. That is nothing it could not get from a real bin next to it.

## Notes

- `stream/` holds the three dumpster models, rebuilt from GTA V's own (`prop_dumpster_01a`, `02a`, `02b`), and the lid clips.
  - The new models: the lid skinned to a hinge bone, as Rockstar did for a later DLC dumpster, and rubbish bags inside.
  - Physics, masses and textures are the originals'.
  - The tools used to build them are not included.
- Undo the dumpster models: delete the three `.yft` files from `stream/`. Dumpsters then keep their stock look and get no lid animation.
