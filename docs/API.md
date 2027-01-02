# BagPlanner API, for addon authors

Your addon can mark items in the player's bags, and BagPlanner does the rest: sell them at the next vendor, list them on the
auction house, disenchant them one per click, or put them in the bank. It works the same on WoW Forever and Retail.

```lua
local api = BagPlanner and BagPlanner.API and BagPlanner.API.v1
if api then
    local ok, reason = api.Mark("MyAddon", bag, slot, "disenchant")
    if not ok then print("Not marked: " .. reason) end
end
```

- [Before you start](#before-you-start)
- [Functions](#functions)
- [What the player sees](#what-the-player-sees)
- [Example: mark everything you just crafted](#example-mark-everything-you-just-crafted)
- [Versions](#versions)

## Before you start

- BagPlanner is optional for the player, so always check that `BagPlanner.API.v1` is there, like above. Add
  `## OptionalDeps: BagPlanner` to your TOC if you need it while your addon loads.
- Every function takes **your addon's name** first. The player sees that name in the tooltip of an item you marked.
- `bag` and `slot` are those of `C_Container`. Only the bags the player carries count, not the bank.
- **Only mark what the player asked for.** Marked items can be sold by themselves at the next vendor.
- Wrong arguments raise an error in your code. Everything that can happen to a player gives `false` and a reason in plain
  English that you can show.

The kinds of marks:

| Kind | What happens with the item |
|---|---|
| `"sell"` | Sold when the player opens any vendor |
| `"auction"` | Waits on the *Auctions* tab, where one click lists one item |
| `"disenchant"` | Waits on the *Disenchanting* tab, where one click disenchants one item. Characters without Enchanting can mail it to their enchanter |
| `"bank"` | Put in the bank when the player opens it |

## Functions

### `Mark(addon, bag, slot, kind)`

Marks the item in that slot. Returns `true`, or `false` and the reason.

- The mark belongs to that exact item or stack, not to the slot and not to every copy. It survives moving, sorting and logging
  out, and is gone once BagPlanner is done with the item.
- An item has one mark. If **you** marked it before, or BagPlanner's Auto-plan did, the new mark replaces the old one.
- If the **player** or another addon marked it as something else, it is refused. If it already has this kind of mark,
  you get `true` and nothing changes.
- BagPlanner's own checks count too: an item without a vendor price can't be marked for sale, a soulbound one not for the
  auction house, and so on.

### `CanMark(addon, bag, slot, kind)`

The same answer as `Mark`, without marking. For a button that is greyed out with the reason in its tooltip.

### `GetMark(addon, bag, slot)`

Returns the kind of mark and who made it: `"player"`, `"auto-plan"` or the name of an addon. Returns `nil` without a mark.

### `Unmark(addon, bag, slot)`

Removes a mark that **you** made. Returns `true`, or `false` and the reason.

### `RegisterForMarksChanged(addon, func)`

Calls `func()` when marks were added or removed, by anyone. Many changes at once give one call, on the next frame. It can't be
taken back, so register once.

### `OpenWindow(addon[, kind])`

Opens the BagPlanner window on the tab of that kind, or on the last one. In combat it may have to wait until combat ends.

## What the player sees

- The icon of the mark on the item in the bags, and in its tooltip "Marked for disenchanting" with "Marked by MyAddon" below.
- The item in the BagPlanner window, where a right-click removes the mark. The player's keys work on it as well.
- Auto-plan leaves your marks alone, like the player's own.

## Example: mark everything you just crafted

```lua
-- Marks up to `wanted` copies of an item for disenchanting. Returns how many are marked now.
local function MarkCrafted(itemID, wanted)
    local api = BagPlanner and BagPlanner.API and BagPlanner.API.v1
    if not api then return 0 end
    local marked = 0
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if marked < wanted and C_Container.GetContainerItemID(bag, slot) == itemID
                and api.Mark("MyAddon", bag, slot, "disenchant") then
                marked = marked + 1
            end
        end
    end
    return marked
end
```

## Versions

`v1` stays as it is: the functions above keep their arguments, return values and kinds. New functions may be added to it. If
something ever has to work differently, that becomes `v2`, next to `v1`.

Everything else on the global `BagPlanner` is for BagPlanner itself and can change at any time.

Missing something? [Tell us on GitHub](https://github.com/MiauwWare/BagPlanner/issues).
