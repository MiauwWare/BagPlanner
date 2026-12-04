# VendorPlanner — project spec for AI assistants

World of Warcraft addon for **Forever** and **Retail**, one TOC and one zip
(`## Interface: 120107, 120105, 16001`). Forever is Classic-era game rules on the **modern** client, so
both clients share the modern APIs (`C_Container`, `C_Item.GetItemGUID`, `TooltipDataProcessor`, the
`Settings` API) and the modern bag layout (reagent bag index, character bank tabs). Forever's game data
is Classic (no real reagent bag, no warband bank).
No external libraries; plain Lua/XML + Blizzard API. Optional integration: **Baganator**.

## Multi-client design (read before adding client-specific code)

- **`Compat.lua` is the only file that knows which client it runs on.** It loads first and exposes
  `ns.Compat`: `flavor`/`isRetail`/`isForever`/`interface`, `CARRIED_BAGS`, `BANK_BAGS`,
  `ForEachBagFrame(fn)`, `GetSellBlockReason(bag, slot)`. Other files ask it; they never test
  `WOW_PROJECT_ID`, the build number or bag IDs themselves. A new client difference = a new Compat field/function.
- Detect by **capability** (API / `Enum.BagIndex` value exists), not by version. Unknown cases must be
  harmless: a bag ID the client lacks reports 0 slots. The bag/bank layout mirrors Syndicator's
  `Core/Constants.lua` (known to work on both clients); check it when a client changes its bags.
- `CARRIED_BAGS` (sold from) must never contain bank or keyring IDs.
- Adding a client: its interface number on the TOC line, Compat branch if its layout differs,
  the CI check in `release.yml`, and RELEASING.md > Supported clients.

Author / credit: **Miauwware** — "Made with love by Miauwware" must stay in the TOC (`## Author`,
`## Notes`), the settings page (last row) and the changelog. Formerly named "JunkPlanner" (renamed
before first release; no data migration was done).

## What it does (user requirements — do not regress)

1. While **not** at a vendor, the user hovers an item in their bags and presses a **configurable keybind**
   (modifiers allowed, e.g. `V`, `ALT-J`, `CTRL-SHIFT-X`) to mark/unmark it "to sell".
   Keybind is set in the addon's own settings (Esc > Options > AddOns > VendorPlanner).
   **Default `V`** ("V for Vendor"): a bare key is deliberate — the user found modifier combos clunky, and the
   override only exists while a bag item tooltip is shown (default `V` = nameplate toggle, lost only then).
   **Keyboard only:** mouse-button bindings never fire while the cursor is over a UI frame (bag slots),
   so the capture UI rejects mouse buttons and a one-time migration (`keyMigrated`) resets old
   `ALT-J`/`BUTTON*` values to the default.
2. Next time a merchant opens, marked items are **sold automatically** (toggleable; `/vplan sell` manual).
3. **Per-instance, not per-itemID.** Two identical items, one marked → only that one is sold.
4. **A stack is one unit.** Split 20 into 10+10, mark one stack → only that stack is sold.
5. Marks **persist** across `/reload`, logout, restarts (SavedVariables).
6. **One-shot.** Once sold, the mark is removed. Nothing is sold "again" later (buyback, new copies).
7. **All settings are findable via the Options search box.**
8. **As lightweight as possible** (see Performance rules).

## Core design decisions

- **Identity = item GUID** (`C_Item.GetItemGUID(ItemLocation)`). Unique per item instance/stack, stable
  across sessions and bag moves/sorting. Never key marks by itemID or bag/slot.
  - Splitting a stack: the original keeps its GUID (stays marked); the split-off part gets a new GUID.
  - Dragging a marked stack *onto* another stack destroys the marked GUID → orphaned mark (cleanable with
    `/vplan prune`). Stacking onto the marked one keeps the mark; the whole stack is sold. Accepted behavior.
- **Keybind = override binding scoped to hover.** `SetOverrideBindingClick(VendorPlannerMarkButton, true, key, ...)`
  only while the real `GameTooltip` shows a bag item; cleared otherwise. Bindings are protected in combat →
  cleared on `PLAYER_REGEN_DISABLED`, re-synced on `PLAYER_REGEN_ENABLED`; no marking in combat (by design).
- **Hover detection** = `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item)` using
  `data.guid`, filtered to `tooltip == GameTooltip` (Baganator/Syndicator scanning tooltips must be ignored).
  Cleared on `OnTooltipCleared`/`OnHide`; every refresh is clear → post-call. Binding sync deferred one frame.
  Fallback without the processor: `hooksecurefunc(GameTooltip, "SetBagItem")`.
- **Selling safety** (`Seller.lua`):
  - `C_Container.UseContainerItem` is only called while `merchantOpen` (`MERCHANT_SHOW`/`MERCHANT_CLOSED`).
    Outside a merchant that call would *use/equip/consume* the item. **Never relax this guard.**
  - Throttled + retrying: ticker 0.2s, ≤4 sells/tick. The server silently drops sells sent too fast (item
    unlocks and stays), so a leftover is re-sent after ~1s (≤10 attempts/item); the session runs until every
    marked item has left the bags, or nothing sold for ~8s (hard stop ~5 min). Each pass also picks up items
    marked during the visit. Ticker exists only during a sale.
  - A mark is removed when its GUID **disappears from carried bags during the session** (sold by us, by hand,
    or another vendor addon like NightVend). After `MERCHANT_CLOSED`, in-flight sales re-checked 1.5s later.
  - `hasNoValue` items cannot be marked and are skipped at sale time.
  - Items whose sale opens a confirmation popup (`Compat.GetSellBlockReason`: refundable purchase,
    loot trade timer) are skipped once per visit, stay marked, and get a chat note. Never sell through a popup.
  - Only carried bags (`Compat.CARRIED_BAGS`: backpack, 4 bags, reagent bag) are sold from. Banked marked items stay marked.

## Settings panel (`Settings.lua` + `Settings.xml`) — read before touching

- Uses `Settings.RegisterVerticalLayoutCategory` + `RegisterProxySetting` + `Settings.CreateCheckbox` /
  `CreateSettingsButtonInitializer(..., addSearchTags=true)` so everything is searchable. A *canvas* layout
  (`RegisterCanvasLayoutCategory`) is NOT searchable — don't go back to it.
- The keybind row is a custom template created with `Settings.CreateSettingInitializer`, pattern copied from
  LFGForever (works on this client). **Taint rules**: custom row templates inherit no Blizzard *row*
  template/mixin and declare no XML scripts; never use `CreateKeybindingEntryInitializer` (taints the
  settings search and Blizzard's keybinding page).
- **Key capture bug to never reintroduce:** `SetScript("OnKeyDown", ...)` implicitly enables keyboard input,
  so a frame with a permanent OnKeyDown handler swallows *all* keys whenever visible (game "freezes").
  The handler is attached only in `StartCapture` and removed (+ `EnableKeyboard(false)`) in `StopCapture`,
  which also runs on button hide and row release.

## Performance rules

- Zero work while idle: no OnUpdate, no BAG_UPDATE listeners, no tickers outside a sale. (Exceptions that
  only run while the user interacts: minimap button OnUpdate while dragging; the sell list window listens to
  `BAG_UPDATE_DELAYED`/`GET_ITEM_INFO_RECEIVED` only while shown.)
- `ns.FireMarksChanged` is coalesced to one call on the next frame (keypress / selling many items = one refresh).
- Baganator refreshes are requested with `{ RefreshReason.ItemWidgets }` only. The default reasons include
  `Searches`, which re-categorizes + re-layouts the whole category view (a visible hitch on every keypress).
- `markCount` is cached; every hot path (`IsSlotMarked`, overlays, Baganator widget, `MERCHANT_SHOW`)
  returns immediately when nothing is marked.
- GUID lookups reuse one `ItemLocation` object (`scratchLoc`) and check `GetContainerItemID` first
  (empty slots skip the GUID call).
- Bag overlays piggy-back on Blizzard's own container refresh hooks (`Compat.ForEachBagFrame`: bag
  windows + retail's `ContainerFrameCombinedBags`); no own bag scans.
- Seller builds one `guid → bag*1000+slot` index per tick (`VP:IndexMarkedInBags`) instead of a scan per item.
- Settings rows are built lazily by Blizzard; nothing UI-related is created at load except the hidden
  bind button and the event frame. The minimap button is created at `PLAYER_LOGIN` (if enabled); the sell
  list window on first open.

## Files

| File | Responsibility |
|---|---|
| `VendorPlanner.toc` | Metadata, SavedVariables, supported clients (`## Interface`), load order (Compat → Core → Visuals → Hover → Seller → SellList → Minimap → ChangelogData → Changelog → Settings.xml → Settings.lua). |
| `Compat.lua` | Per-client differences (see Multi-client design), incl. `CreatePanelFrame` (modern `DefaultPanelFlatTemplate` window or classic fallback, used by the sell list and What's new windows). Loaded first; no events, no frames at load. |
| `Core.lua` | DB init/defaults, GUID helpers, mark API (`VP:Mark/Unmark/Toggle/IsMarked/IsSlotMarked/FindInBags/IndexMarkedInBags/Prune/PrintList`), event bus (`ns.RegisterEvent`), `ns.OnMarksChanged`, slash commands (`ns.RunCommand`). |
| `Visuals.lua` | Tooltip lines (`ns.DecorateTooltip`), coin overlay on Blizzard bag buttons, Baganator corner widget `vendorplanner_marked`. |
| `Hover.lua` | Hover state, scoped override binding (`ns.SyncBinding`), `ns.ToggleHovered`. |
| `Seller.lua` | Merchant session / selling loop. |
| `SellList.lua` | Sell list window (`ns.ToggleSellList`, `ns.GetSellSummary`): rows `Nx [icon][link] value` + total, title "VendorPlanner - Sell List (N)", vertical resize, position saved in `db.listWindow`. |
| `Minimap.lua` | Minimap button (`ns.UpdateMinimapButton`): left = sell list, right = settings, drag = `db.minimapAngle`. |
| `ChangelogData.lua` | **GENERATED** from `CHANGELOG.md` by `tools/make_changelog.py`. Never edit by hand. |
| `Changelog.lua` | What's new window (`ns.ShowChangelog/ToggleChangelog`): version list left, notes right; after an update: one chat line, or the window if the user opted in (`showWhatsNew`, default **off** by user choice; `db.lastSeenVersion`). |
| `Settings.xml` / `Settings.lua` | Row templates + mixins, settings category, `ns.OpenSettings`. |
| `.pkgmeta`, `.github/workflows/release.yml`, `CHANGELOG.md`, `RELEASING.md` | CurseForge packaging/release (how-to: `RELEASING.md`). |
| `tools/make_logo.py` | Dependency-free logo generator (SDF shapes, writes PNG/TGA by hand). Edit the design there and rerun `python tools/make_logo.py`; never hand-edit the outputs. |
| `media/logo.tga` | 64x64 32-bit TGA in-game icon (`## IconTexture`, path without extension). Shipped. |
| `art/logo.png`, `art/logo-64.png` | 512px CurseForge avatar + 64px preview. Not shipped (`.pkgmeta` ignores `art/`, `tools/`). |

Logo design: a slightly tilted clipboard with a sell-list (two ticked boxes = marked items, one empty)
and a cat-eared gold coin in front (vendor money; the cat ears are the Miauwware signature), on a purple
rounded tile with a gold rim, sparkle top-right. Must stay readable at 64px — check `art/logo-64.png`. Original artwork — keep it that way (no Blizzard icon assets).

Shared state lives on the addon namespace `ns`; `_G.VendorPlanner` exposes the `VP` API.

## Saved data

- `VendorPlannerDB` (account): `keybind` (string, `""` = disabled), `autoSell`, `announce`, `showOverlay`, `showHint`, `showMinimap`, `showWhatsNew`;
  UI state (no settings row): `minimapAngle`, `listWindow`, `changelogWindow`, `lastSeenVersion`.
- `VendorPlannerCharDB` (per character): `marks[guid] = { itemID, link, count, markedAt }`.
  `link`/`count` are display-only (refreshed when listing/selling); the GUID key is the source of truth.
- New settings: add to `ns.DEFAULTS` (Core.lua) and a `Proxy(...)` row in Settings.lua.

## Slash commands

`/vplan` or `/vendorplanner` → settings · `window` (sell list) · `changelog` (what's new) · `list` · `sell` (at vendor) · `prune` (needs bank open, or `prune force`) · `clear`.

## Releasing (CurseForge)

**Follow [RELEASING.md](RELEASING.md)** (single source for humans and AI): version numbers, changelog,
tagging, checks, troubleshooting. Pushing a release tag publishes to all players: never tag or push a
release without the user's explicit go-ahead for that version.

In short: tag `vX.Y.Z` → GitHub Action (`.github/workflows/release.yml`) runs
`tools/make_changelog.py --check` and checks the TOC still lists a Forever and a Retail interface, then
BigWigsMods/packager uploads ONE file to CurseForge (project `1844528`) tagged with every client on the
`## Interface` line (16xxx → Forever, 12xxxx → Retail) and creates a GitHub release. `## Version: @project-version@` is
filled in from the tag. `.pkgmeta` lists the developer-only files that are not shipped.

### Changelog (single source: `CHANGELOG.md`)

`CHANGELOG.md` feeds both CurseForge (`.pkgmeta` manual-changelog) and the in-game What's new window via
the generated `ChangelogData.lua`. Write notes for players. Keep to the supported Markdown subset (see the
script's docstring): `## vX.Y.Z (date)`, `### New/Improved/Fixed/Removed` (colored in game), `-` bullets
(2-space nesting), paragraphs, `**bold**`, `` `code` ``. New work goes under `## Unreleased` (shown only in
dev checkouts, as "In development"). Always regenerate after editing (`python tools/make_changelog.py`).
Data is wrapped in `ns.GetChangelogData()`, so nothing is built until the window opens; the window only
renders the selected version from pooled font strings.

## Conventions

- Guard APIs that might not exist on this client. Language-server warnings on guarded fallbacks and on
  Settings globals (`CreateSettingsButtonInitializer`, `DefaultTooltipMixin`, …) are expected.
- No taint: never touch secure frames or call protected functions; only insecure frames/hooks.
- Chat output via `ns.Print`. Only edit inside `VendorPlanner/` (the AddOns folder holds third-party addons).
- Testing is manual in-game (`/reload`), on **both** clients before a release (RELEASING.md step 3): mark/unmark via key, `/vplan list`, split a stack and mark one half,
  mark one of two identical items, `/reload` then vendor, buy back a sold item (must not be re-sold), enter
  combat while hovering (binding must release), open settings and type normally (no key swallowing), search
  "sell"/"keybind" in Options.
