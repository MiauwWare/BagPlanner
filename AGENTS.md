# BagPlanner — project spec for AI assistants

World of Warcraft addon for **WoW Forever** and **Retail**, one TOC and one zip. Forever has the modern bag layout too
(reagent bag index, character bank tabs), but Classic's game data: no real reagent bag, no warband bank.
Optional integrations: **Baganator** (corner icons, through its public `Baganator.API`) and **Auctionator** (prices, through its
public `Auctionator.API.v1`).

What holds for all of Miauwware's addons (code rules, text, testing, which skill to use) is in the `AGENTS.md` of the
AddOns folder. This file has only what is specific to BagPlanner.

Repository: https://github.com/MiauwWare/BagPlanner. CurseForge project **1844528**.

**Never tag or push a release, and never push to `main`, without the user's explicit go-ahead for that version** (a beta
too). The steps are in the `wow-addon-release` skill, what is special here in [RELEASING.md](RELEASING.md).

Released as **VendorPlanner** (v1.0–v1.2; renamed to BagPlanner once it planned disenchanting too, with a data migration: see
Renamed). Before its first release it was called "JunkPlanner" (no migration for that one).

## Multi-client design (read before adding client-specific code)

- `ns.Compat` has `flavor`/`isRetail`/`isForever`/`interface`, `CARRIED_BAGS`, `BANK_BAGS`, `ForEachBagFrame(fn)`,
  `GetSellBlockReason(bag, slot)`, `PlayerFullName()`/`PlayerSurname()`/`HasSurnames()`. The other files never look at bag IDs
  themselves.
- A bag ID that the client lacks reports 0 slots, so an unknown one does no harm. When a client changes its bags, check
  `Enum.BagIndex` in the game, and Blizzard's own bag and bank code.
- `CARRIED_BAGS` (sold from) must never contain bank or keyring IDs.
- **Character names on Forever have two parts**: a first name and a surname ("Vystery Smith"), and one
  player's characters often share the first name. `UnitName("player")` returns the surname as its second value
  there (on Retail that value is the realm, nil for the player). Always use `Compat.PlayerFullName()` /
  `Compat.HasSurnames()`, keep the space when storing a typed name (only trim + collapse spaces), and
  compare full names; a first name alone never identifies a character.
- Adding a client: its interface number in **both** TOCs (`BagPlanner.toc` and the legacy stub, see Renamed), a Compat branch if
  its layout differs, and "A new kind of client" in the `wow-addon-patch` skill.

## Renamed from VendorPlanner (read before touching saved variables, the TOC or packaging)

WoW keeps saved variables per addon **folder**, so a renamed addon can't see its old data, and an updater
may leave the old folder next to the new one (both would run). The fix, kept for as long as players may
still be on VendorPlanner data:

- **Same CurseForge project** (`## X-Curse-Project-ID: 1844528`): existing installs get BagPlanner as a
  normal update. Never create a new project for it.
- **Stub addon** `Legacy/VendorPlanner/` (TOC + a comment-only `Stub.lua`, `## X-BagPlanner-Stub: 1`).
  `.pkgmeta` `move-folders` ships it as a top-level `VendorPlanner` folder. It declares the old
  `VendorPlannerDB` / `VendorPlannerCharDB`, so the game keeps loading the old files; and because it has
  the old folder name, installing it replaces the old addon's TOC, so the old code can't run.
- `BagPlanner.toc` lists `VendorPlanner` in `## OptionalDeps` (stub loads first). `Core.lua`
  `ImportOldName()` (at `ADDON_LOADED`): if `BagPlannerDB` / `BagPlannerCharDB` is nil, adopt the old table;
  if the character data already exists (BagPlanner ran once without the stub), merge the old marks in
  (never overwrite a current mark). Then set the old globals to nil (the stub's files are written back
  empty). Per account once, per character at each character's first login. One chat line after the
  account import.
- Old full addon still loaded (no `X-BagPlanner-Stub` metadata, e.g. a partial manual install): at
  `PLAYER_LOGIN`, `C_AddOns.DisableAddOn("VendorPlanner", UnitName("player"))` + a chat line asking for
  `/reload`. **This character only, never all**: the enabled state is stored per folder name, so a global
  disable would also switch off the stub later and the other characters' data would never be imported.
- **The stub's `## Interface` line must equal `BagPlanner.toc`'s** (an out-of-date stub isn't loaded and
  the import silently stops). `release.yml` fails the release otherwise.
- The old slash commands `/vplan` and `/vendorplanner` were removed on purpose (only `/bplan`, `/bagplanner`).
- Kept on purpose: Baganator widget **IDs**
  `vendorplanner_marked` / `vendorplanner_disenchant` (Baganator saves corner settings by ID; only the
  labels say BagPlanner). Widgets added after the rename use `bagplanner_*` (`bagplanner_bank`, `bagplanner_auction`). The GitHub repo is `MiauwWare/BagPlanner` (renamed; old URLs redirect).
- Released changelog entries keep the old name (history). Dev testing of the import: make
  `AddOns/VendorPlanner` a copy of (or junction to) `Legacy/VendorPlanner`, since WoW doesn't load nested folders.

## What it does (user requirements — do not regress)

1. While **not** at a vendor, the user hovers an item in their bags and presses a **configurable keybind**
   (modifiers allowed, e.g. `V`, `ALT-J`, `CTRL-SHIFT-X`) to mark/unmark it "to sell".
   Keybind is set in the addon's own settings (Esc > Options > AddOns > BagPlanner).
   **Default `V`** ("V for Vendor"): a bare key is deliberate — the user found modifier combos clunky, and the
   override only exists while a bag item tooltip is shown (default `V` = nameplate toggle, lost only then).
   **Keyboard only:** mouse-button bindings never fire while the cursor is over a UI frame (bag slots),
   so the capture UI rejects mouse buttons and a one-time migration (`keyMigrated`) resets old
   `ALT-J`/`BUTTON*` values to the default.
2. Next time a merchant opens, marked items are **sold automatically** (toggleable; `/bplan sell` manual).
   Items still tradeable (loot trade timer) ask first in a popup, unless `sellTradeable` is on.
3. **Per-instance, not per-itemID.** Two identical items, one marked → only that one is sold.
4. **A stack is one unit.** Split 20 into 10+10, mark one stack → only that stack is sold.
5. Marks **persist** across `/reload`, logout, restarts (SavedVariables).
6. **One-shot.** Once sold, the mark is removed. Nothing is sold "again" later (buyback, new copies).
7. **All settings are findable via the Options search box.**
8. **As lightweight as possible** (see Performance rules).

### Disenchant planning (added after v1.2.0)

9. A per-character **mode** (dropdown, replaced the old on/off checkbox at the user's request): `"all"`,
   `"tradable"` (only items this character can mail, i.e. not soulbound: breakdown, hint and disenchant
   marking skip soulbound items; the advice on a soulbound **bag** item says "Best: Vendor (soulbound)",
   user request after v1.6.3: such a character can neither disenchant nor mail it; `ns.GetBagAdvice`) or `"off"`. Default: **all if the character knows Disenchant** (spell 13262, same
   ID on both clients), **tradable for every other character** (user choice: alts see what is worth mailing
   to their enchanter). `BagPlannerCharDB.disenchant`: `nil` = automatic (follows the profession), or the
   chosen mode; picking the automatic value stores `nil` again. Old saved `true`/`false` read as all/off.
10. A second configurable hover key (**default `X`**: `D` is a movement key, and the override would take it
    away mid-move) marks/unmarks an item "to be disenchanted". Same identity rules as sale marks
    (per GUID, persistent, one-shot). An item is in one mark set at a time:
    marking in one set removes it from the others. The two keys must differ (settings refuse a duplicate;
    load clears `deKeybind` if it equals `keybind`).
11. **Vendor or disenchant advice**: a tooltip line on **every** disenchantable item tooltip ("Best: Disenchant ~X (vendor Y)";
    bags, quest rewards, trade/profession/loot/mail/merchant windows, equipped items, chat links),
    from `Auctionator.API.v1.GetDisenchantPriceByItemLink` vs the vendor price; a tie goes to the vendor.
    No Auctionator / no scan = no advice, `?` in the list. Setting `showAdvice`.
12. **Disenchanting tab** of the list window with a button that disenchants the marked items in the
    bags **one per click** and shows which item is next (gold bar on its row; the button's tooltip is that item).
13. **One list window, a tab per mark set**: Vendoring and Disenchanting (hidden while disenchant planning is
    off and nothing is marked for it), with counts on the tabs; the last tab is remembered (`db.listTab`).
14. **Disenchant breakdown** on every disenchantable item tooltip, as in 11 (setting `showBreakdown`): each material with
    its quantity range (`2-5x`), chance (`75%`) and its share of the expected value, then "Expected disenchant
    value" (the Auctionator API total). Like the user's reference screenshot.

### Bank planning (added after v1.4.1)

15. A third configurable hover key (**default `N`**: `B` opens/closes the bags and is pressed with the cursor
    still over a bag item) marks/unmarks an item "for the bank". Same identity rules (per GUID, persistent,
    one-shot). An item is in **at most one** of the sets (sale / disenchant / bank / auction). Only items in the
    **carried** bags can be marked (validate refuses bank items); the bank key is not even bound while a bank
    item's tooltip shows. The mark keys must all differ (settings refuse a duplicate; load clears
    `bankKeybind` if it equals `keybind` or `deKeybind`).
16. When the bank opens, marked items in the bags are **deposited automatically** (setting `autoDeposit`;
    manual: the Banking tab's Deposit button or `/bplan deposit`). Items marked while the bank is open go in
    right away (with `autoDeposit`). Into the **character's own bank** only (never the warband bank).
17. **Banking tab** of the list window: every bank mark, no value column (the total line counts the items in
    the bags), a Deposit button (enabled only at the bank). Always shown.
18. Chat summary after depositing (`announceDeposit`); a full bank / leftover items are **always** reported.

### Settings pages (added after v1.4.1)

19. The settings are split into **pages** (the user found one long page unwieldy): the main BagPlanner page
    (general options, updates, credit) and a page per plan below it in the AddOns list: **Vendoring**,
    **Auction house**, **Disenchanting**, **Banking**, **Auto-plan**. Requirement 7 still holds: every option is found by the Options search.

### Mailing to the disenchanter (added after v1.5.0)

20. On a character that **doesn't know Disenchant**, disenchant marks are items to mail to the
    **disenchanter**: a name the user types (user choice: no auto-detection), saved **per realm**
    (`db.deMailTo[realm]`), settings row on the Disenchanting page or `/bplan mailto Name`.
21. At a mailbox with the **Send Mail tab** shown, one click mails every mailable marked item (button below
    the mail window, the Disenchanting tab's button in mail mode, or `/bplan mail`), 12 per mail, chained.
    Marks are removed after a successful send (one-shot).
22. **Auto-mark on arrival** (user choice): when any character takes such an item out of the mail it is
    marked for disenchanting there.

### Auto-plan (added after v1.6.3)

23. **Auto-plan tab** of the list window (`PlanList.lua`; user wish: independent of the bag addon, so no
    button in bag frames): a live preview of the carried bags grouped **Auction house / Sell / Disenchant / No longer
    planned / Kept**, every row with its reason (short note + tooltip detail), a gold bar on rows Apply changes. Every
    group folds (+/- button or click on the header; Kept starts folded). **Checkboxes** (user wish: better UX)
    on Auction house / Sell / Disenchant rows: untick = skipped for now (the row stays in place, faded, note "skipped", out of
    the totals and of Apply); the group header's checkbox ticks / unticks the whole group and its text says
    "n of m". Kept unfolded shows one foldable sub-group per reason (`e.group`: the note, or a stable name where
    notes differ per item, e.g. "AH 240%" → "worth more on the auction house"), biggest first, open by default
    only with ≤ 10 kept items. A **"how it works"** line on top until the first Apply from the tab, or until
    clicked (`db.planHelpSeen`). **Notices** when prices are missing (no Auctionator / nothing priced /
    no disenchant prices, from `plan.stats`) or disenchant planning is off. Footer: **Rules** (the rules in place
    of the list), **Undo** (shown while the last Apply can be taken back), **Apply**. The preview is the
    confirmation (no popup). `/bplan plan` (tab), `/bplan plan apply`, `/bplan plan undo`.
24. **Rules** (`Planner.lua`): ONE table `ns.PLAN_RULES` draws both the settings page **Auto-plan** (searchable)
    and the tab's Rules view; flat account-wide `db.plan*` keys. Rule types: `bool`, `quality`, `number` (whole
    number, `unit` text: `%`, gold / silver icon; `joins` = drawn on another rule's row in the Rules view, e.g.
    gold + silver boxes side by side (user request); the settings page keeps a slider row for each). In the
    Rules view a quality rule opens a menu of the qualities (radio choices).
    Decision order, first match wins:
    (1) always kept: marked by the player (any set, incl. bank), keep list (`db.planKeepList[itemID]`, true =
    keep, false = plan a built-in one; account-wide by user choice), built-in tools (`BUILTIN_KEEP`: hearthstone,
    mining pick, rods, fishing poles, soul shard...), skipped for now (session), kept one (`char.planSkip[guid]`),
    quest/key/ammo/quiver/bag/glyph/pet/mount/toy/token/profession-tool classes, shirts + tabards, Legendary+,
    no vendor value, item data not loaded; (2) keep rules: equipment sets (both checks: the slot's
    `GetContainerItemEquipmentSetInfo` and every item ID in `C_EquipmentSet.GetItemIDs`, i.e. all copies: safe
    side on purpose); non-gear only: **items you can open** (`planKeepOpenable`: container info `hasLoot`, or a
    tooltip line `ITEM_OPENABLE` / `LOCKED`; read once per GUID, cached for the session), **profession
    materials** (`planKeepProfMats`, quality ≥ 1, see 29); (3) category: junk (grey: sell), gear (max quality;
    possible upgrades: item level above the lowest equipped in its slots, no red tooltip line, and **not lighter
    armor** (cloth 1 .. plate 4, cloaks excluded) than the piece worn in that slot; then the vendor-or-disenchant
    advice `ns.GetBagAdvice`, disenchant only if `ns.CheckDisenchantable` else sell; then the AH check against
    the better of vendor and disenchant value, so DE-worthy gear isn't kept for a smaller AH price; no DE
    price → keep; disenchant planning off / no Auctionator → sell), materials (trade goods / reagents / gems /
    enhancements; max quality; the AH decides), consumables (off; "10+ levels below you" sub-option), recipes
    (off; "already known" sub-option), other (max quality; the AH decides). Defaults (user: "go with your
    defaults"): junk on, gear on up to Rare, materials on up to Uncommon, consumables off, recipes off, other on
    up to Common, keep sets + upgrades + openable + profession materials (incl. alts) on, AH check on at 200%,
    minimum profit 0g 0s, no price → keep, plan at vendor off (vendor limit 0g 0s = none).
    **AH check** (`ns.GetAuctionPrice`, by link then item ID): the price counts **after the 5% auction cut**
    (`AH_CUT`); net ≥ `planAHPercent` % of the base (vendor price; gear planned for disenchanting: its
    disenchant value) **and** (net − base) × stack count ≥ the minimum profit (`planAHMinProfitGold` /
    `planAHMinProfitSilver`, user request) → **marked for the auction
    house** (`planAuction`, on; off = kept); percentage met but profit too low → the item goes on (sold /
    disenchanted, the row's detail says why). Bound items skip it (can't be auctioned). No price: materials /
    other → keep unless `planSellNoPrice`; other categories → not held back.
    **`planSellVendor`** (on; 2027-01-02): off = whatever would be sold to a vendor is kept instead.
25. **The planner owns its marks**: `MarkSet:Mark(bag, slot, auto)` stores `auto = true`. Apply adds planned
    marks (moving an auto mark between sets is an add) and removes auto marks the rules no longer want
    (only for items in the carried bags); it never touches the player's marks. The player removing an auto
    mark (key toggle or list right-click: `MarkSet:UnmarkByUser`) records `char.planSkip[guid] = time` so
    that instance isn't planned again (dropped after 90 days). Bag tooltip of an auto mark says "Planned by
    Auto-plan". At `PLAYER_LOGIN` auto marks on kept items (keep list changed on another character, or a kept
    instance) are removed before a vendor can sell them.
26. Optional **plan at the vendor** (`planOnVendor`, default off): `MERCHANT_SHOW` → `Plan.Apply(true, limit)`,
    then `Seller:Start` (Seller's own handler ran first and only starts with marks already present). **Vendor
    limit** (`planVendorMaxGold` / `planVendorMaxSilver`, 0 = none): items planned for sale worth more (whole
    stack) aren't marked there and wait for an Apply from the tab (chat line), since hands-off selling doesn't
    ask and buyback holds 12 items.
27. **Leaving an item out**, three reaches (user request: a temporary way besides "all characters, forever"),
    the tab's right-click **menu** (`Compat.ShowContextMenu`: `MenuUtil` context menu, or a small own menu where
    the client lacks it): **Skip for now** (planned items only; same as unticking: this instance until logout /
    reload, `sessionSkip`, not saved; the item keeps its planned action flagged `skipped`),
    **Keep this one** (this instance on this character until planned again: `char.planSkip`), **Always keep
    <item>** (every copy, all characters: keep list; for a built-in tool "Plan <item> anyway" / "Always keep
    again"), and **Plan it again** for a skipped / kept item. Items the player marked get only the keep list
    entry. Each choice removes Auto-plan's marks on what it covers at once (never the player's marks). Rules
    view: counts + "Plan them again" (`Plan.ClearSkips`) and "Empty keep list".
28. **Undo** the last Apply (session; also after a vendor Apply): removes the marks it added that are still
    Auto-plan's, puts back marks it moved (`prevEntry`) or removed when the item is still in the bags and
    unmarked (`MarkSet:Restore`). Sold items can't come back (buyback can).
29. **Profession materials** (user request): learned when a profession window opens/updates
    (`Compat.PROFESSION_WINDOWS` events, registered only when `Compat.IsEventValid`; reads debounced, only while
    that window is open): `Compat.ProfessionWindow(kind)` → name + reader of every required material of every
    known recipe. Retail (`C_TradeSkillUI`) is complete: replaces the profession's list, read once per window
    open (again on `NEW_RECIPE_LEARNED`); the Classic API lists only what the window shows (collapsed headers,
    filters), so reads are added to what was known. Skipped: someone else's (linked / guild / NPC) professions.
    Stored account-wide `db.planReagents[charKey][profession][itemID]`; the plan uses this character's, plus
    (`planKeepProfMatsAlts`) other characters' on this realm (charKey "Full Name-Realm", `ns.CharKey`). Rules
    view: what was learned + "Forget" (this character).

### Selling on the auction house (user request, 2027-01-02)

30. A fourth configurable hover key (**default `G`**) marks/unmarks an item "for the auction house". Same identity rules
    (per GUID, persistent, one-shot, one set at a time). Carried items only; soulbound, account-bound and quest items are
    refused. Load clears `ahKeybind` if it equals another BagPlanner key.
31. **Auctions tab**: every auction mark with its price, and **one button** that looks up all prices with one click and then
    lists **one auction per click or mouse wheel step** (user choice, after hearing that the game allows one post per
    press and that TSM has the same limit). If the wheel turns out not to work in the game, only clicking stays.
32. **Price of one**, first match wins: typed by the player; own listing is the cheapest → the same price (never undercut
    yourself); the cheapest listing of someone else minus the undercut (**fixed amount or percentage**, the player's choice;
    default fixed 1 silver); nobody lists it → Auctionator's last known price, no undercut; unknown → a popup asks.
33. **Too low = skipped** (user choice), for the player's own marks too: when the real price, after the 5% cut, doesn't reach
    the Auto-plan limits or earns less than a vendor (gear: or disenchanting), the item isn't listed, stays marked, and the row
    says why. Right-click: List it anyway / Set my price / Look up the price again / Mark it for the vendor / Unmark.
34. **Auction character** (user request: many players have one "bank and auctioneer"): a typed name, saved **per realm**
    (`db.aucMailTo[realm]`), settings row on the Auction house page or `/bplan ahto Name`. Other characters mail their auction
    marks to it in one click; marked again on arrival. Listing on the current character stays possible.
35. **Auto-plan marks for the auction house by default, for everyone** (user choice; only on Apply), with separate switches to
    turn off the auction house (`planCheckAH`, `planAuction`) or the vendor (`planSellVendor`).

### Public API (user request, 2027-01-02)

36. **Other addons can mark items** through `BagPlanner.API.v1` (`API.lua`), documented for their authors in `docs/API.md` and
    for players in `docs/GUIDE.md`. Purrfit is the first to use it. See "Public API" below for what must stay true.

## Public API (read before touching API.lua)

- `BagPlanner.API.v1`: `Mark`, `CanMark`, `GetMark`, `Unmark`, `RegisterForMarksChanged`, `OpenWindow`. Every function takes the
  calling addon's name first. Kinds: `"sell"`, `"auction"`, `"disenchant"`, `"bank"`. Everything else on `_G.BagPlanner` (the `VP`
  methods) is older, internal and not documented.
- **v1 never breaks**: arguments, return values and kinds stay. Adding a function is fine; a change that breaks a caller becomes
  `v2` next to it. Change `API.lua`, `docs/API.md` and `tools/test_api.py` together.
- **It only marks.** No function may sell, list, mail, disenchant or deposit, and none may skip a mark set's `validate`.
- **The player's marks are untouchable**: an addon can't replace or remove a mark without `by`, nor one with another addon's
  name. Auto-plan's marks may be replaced. A mark's entry has `by = <addon>`; `auto` and `by` are never both set.
- Mistakes in the caller's code raise an error at the caller's line; what can happen to a player returns `false` + a reason
  that can be shown to them.
- Auto-plan, the sellers and the lists treat such a mark like the player's own. Only the tooltip ("Marked by X") and the Auto-plan
  reason name the addon. Mailed items are marked again on arrival without `by`.

## Core design decisions

- **Identity = item GUID** (`C_Item.GetItemGUID(ItemLocation)`). Unique per item instance/stack, stable
  across sessions and bag moves/sorting. Never key marks by itemID or bag/slot.
  - Splitting a stack: the original keeps its GUID (stays marked); the split-off part gets a new GUID.
  - Dragging a marked stack *onto* another stack destroys the marked GUID → orphaned mark (cleanable with
    `/bplan prune`). Stacking onto the marked one keeps the mark; the whole stack is sold. Accepted behavior.
- **Keybind = override binding scoped to hover.** `SetOverrideBindingClick(BagPlannerMarkButton, true, key, ...)`
  only while the real `GameTooltip` shows a bag item; cleared otherwise. Bindings are protected in combat →
  cleared on `PLAYER_REGEN_DISABLED`, re-synced on `PLAYER_REGEN_ENABLED`; no marking in combat (by design).
- **Hover detection** = `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item)` using
  `data.guid`; marks, hint and bindings only for `tooltip == GameTooltip` showing a bag item.
  Cleared on `OnTooltipCleared`/`OnHide`; every refresh is clear → post-call. Binding sync deferred one frame.
  Fallback without the processor: `hooksecurefunc(GameTooltip, "SetBagItem")` + the other item setters.
- **Every other item** (no GUID, or a GUID outside the bags: trade, profession, loot, mail, merchant windows,
  quest rewards, equipped items, chat links): the same post-call adds only the breakdown + advice
  (`ns.DecorateItemTooltip`, after the cheap `ns.ShowsDisenchantInfo()` gate; cached per link, count 1). Link =
  `data.hyperlink`, unless it names another item than `data.id` (a recipe can carry its product's link).
  Only display tooltips (`IsDisplayTooltip`): `GameTooltip`, `ItemRefTooltip`, `GameTooltipTooltip` (embedded),
  addon tooltips named `NotGameTooltip*`: the set Auctionator/Syndicator decorate. Hidden scanning tooltips
  are ignored, and so is tooltip info with `excludeLines`. No mark hint or binding: these can't be marked.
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
  - Items whose sale opens a confirmation popup (`Compat.GetSellBlockReason`): a **refundable purchase** is
    skipped once per visit, stays marked, and gets a chat note. Never sell those through a popup.
  - **Still tradeable** (loot trade timer; user request): by default BagPlanner asks first with its own popup
    (`BAGPLANNER_SELL_TRADEABLE`, Sell / Keep, one item at a time, queue independent of the sale session;
    any other way the popup closes = Keep, item stays marked). With `sellTradeable` on, the loop sends them
    without asking. Either way the sale is `UseContainerItem` (the game puts the item on the cursor and fires
    `MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL`), and the handler calls `SellCursorItem()` (what Blizzard's
    popup's OnAccept does) **only** for the sale we just sent (`expect`, ≤2s, same itemID on the cursor);
    the player's own sales get Blizzard's popup as usual. Blizzard's popup is never touched (it hides itself
    when the cursor is empty). Nothing else is sent while the cursor holds an item or `expect` is live.
    Unverified in game: that `SellCursorItem` from addon code works without a hardware event.
  - Only carried bags (`Compat.CARRIED_BAGS`: backpack, 4 bags, reagent bag) are sold from. Banked marked items stay marked.
- **Mark sets** (`Core.lua`): `ns.SellMarks` (`char.marks`), `ns.DisenchantMarks` (`char.deMarks`),
  `ns.BankMarks` (`char.bankMarks`) and `ns.AuctionMarks` (`char.aucMarks`), one `MarkSet` class (cached count,
  `Mark/Unmark/Toggle/IsMarked/IsSlotMarked/IndexInBags/PruneMissing`, a `validate(bag, slot, info)` hook;
  `Mark` unmarks the GUID in every other set). The original `VP:*` methods are the sell set and are what
  `Seller.lua` uses; the Seller only ever sees sale marks, so a disenchant or bank mark can never be sold.
- **Deposit safety** (`Depositor.lua`):
  - Items are moved with `C_Container.PickupContainerItem(bag, slot)` + `PickupContainerItem(bankBag, bankSlot)`
    + `ClearCursor()` (Baganator's bank transfer pattern), **never `UseContainerItem`**: with another window
    open that would trade / mail / use / equip the item. Worst case here: the bank refuses it and
    `ClearCursor` returns it to its slot.
  - Moves only while `ns.bankOpen`, out of combat, with an **empty cursor** (never disturb a dragged item)
    and **no spell cursor** (`SpellIsTargeting()`): picking an item up then is a click on it and would cast
    the waiting spell (Disenchant, an enchant) on the marked item. **Never relax these.**
  - Only from carried bags, only into `Compat.DEPOSIT_BAGS` (character bank tabs; no warband / reagent bank).
    Target choice per item: a bank stack of the same item it fits on whole, else an empty slot in a
    general bag (bag family 0), else a bank stack with some room. A target slot is reserved for ~1s after a move.
  - Session like the Seller: ticker 0.2s, ≤4 moves/tick, re-send after ~1s (≤10 attempts/item), stop after
    ~8s without progress (hard stop ~5 min); "every item still to go has no room" ends it at once (bank full),
    unless the bank reads 0 slots (may still be loading: waits for the stall stop).
  - A mark is removed when its GUID **leaves the carried bags while the bank is open** (by us or by hand; a
    stack merged onto a bank stack loses its GUID, so "gone" is the test, not "found in the bank"). Plus
    `DropBanked`: at bank open (with bank marks) and close, marks whose GUID is in a bank bag are removed.
    After `BANKFRAME_CLOSED`, moves still in flight (locked) are re-checked 1.5s later.
- **Auction safety** (`Auctioneer.lua`; checked in Blizzard's interface code of both games, 2027-01-02):
  - `C_AuctionHouse.PostItem` / `PostCommodity` / `ConfirmPost...` only work in the player's own click or key press, one per
    press. So posts are only ever sent from `Auctioneer:ListNext`, called by the button's OnClick / OnMouseWheel. Never from
    a timer or event. Searches have no such limit (100 per minute).
  - Right before a post: the listing is still the one the button showed (item, count, price), same GUID in the slot, still
    marked, not locked, `IsSellItemValid`, empty cursor, no spell cursor, price younger than 5 minutes, deposit affordable.
    One post at a time. **Never relax these.**
  - The game's "are you sure" (the post returns true) is answered by another **click** on the button, never by the wheel;
    right-click cancels. Blizzard's own popup only confirms what its sell page posted, so it is hidden for ours.
  - A search without an answer (6s, 2 tries) is "failed", **never** "nobody lists it": that would list at an old price.
  - Prices are rounded **down** to whole silver, unless `C_AuctionHouse.SupportsCopperValues()`.
  - Marked stacks of one commodity are posted together (the post takes a count, not a stack). Gear is searched with item level
    and suffix zeroed (`SendSellSearchQuery`, as Blizzard's sell page does) and compared per item level + suffix.
  - A mark goes after `AUCTION_HOUSE_AUCTION_CREATED`, or when its item left the bags while the auction house was open
    (listed by hand). Errors and timeouts keep it.
  - A post blocked from the mouse wheel (`ADDON_ACTION_BLOCKED` / `FORBIDDEN`) turns the wheel off for the session, with a chat line.
  - **Not seen in the game yet**: whether a wheel step may post; whether a search for an item nobody lists gets an answer
    (else those items end as "failed"); with two stacks of a commodity and one marked, which one is taken; whether Forever
    takes copper; the icon `Interface\Minimap\Tracking\Auctioneer`. Write the answers here, with the date.
- **Mail safety** (`Mailer.lua`; two `ROUTES`, `disenchant` and `auction`, one after the other, same rules):
  - Attach = `C_Container.PickupContainerItem(bag, slot)` + `ClickSendMailItemButton(i)` (a refused item is
    returned with `ClearCursor`), then `SendMail(recipient, subject, "")` (`BagPlanner: for disenchanting` / `BagPlanner: for the auction house`: the
    receiving side knows the route by it). **Never
    `UseContainerItem`.**
  - Only while the mailbox is open (`MAIL_SHOW`/`MAIL_CLOSED`) **and** `SendMailFrame` is shown, out of
    combat, with an **empty cursor** and **no spell cursor** (same reasons as the Depositor), and only when the
    send form holds no attachments, money or COD of the player's own (SendMail would send them too). Never relax these.
  - Only items marked for the route, in carried bags, that are mailable (`ns.IsBagItemMailable`: not bound, or
    account-bound), not locked, and without `Compat.GetSellBlockReason` (refundable: attaching asks to confirm).
  - One mail at a time: the next is attached 0.5s after `MAIL_SEND_SUCCESS`; `MAIL_FAILED` →
    `ClearSendMail()` (attachments back to the bags, still marked) and stop; 15s without an answer → stop;
    mailbox closed → stop. Refuses to mail to the playing character (full name compare, see Multi-client design).
  - Sent items: unmarked, GUID recorded in account-wide `db.deMailed[guid] = { itemID, link, to, from, at, kind }`
    (`kind` = `"auction"`; none = disenchanting, also in older records). Receiving (while the mailbox is open, only if something is on its way): `BAG_UPDATE_DELAYED` scan, a GUID
    in `deMailed` (not on the `from` character) → marked again in the route's set. Fallback in case a mailed item gets
    a new GUID: `hooksecurefunc` on `TakeInboxItem`/`AutoLootMailItem` notes item IDs of mails with our
    subject; new GUIDs (not in the bag snapshot) of those IDs that carry no mark yet are marked. Records
    older than 31 days are dropped at login. Unverified in game: whether GUIDs survive mail.
- **Disenchant safety** (`DisenchantList.lua`): casting is protected, so the button is our own
  `SecureActionButtonTemplate` (`type=spell`, `spell`=Disenchant name, `target-bag`/`target-slot`; the
  pattern EllesmereUIBags uses on Forever). Rules:
  - Attributes are set **only out of combat**. Once the button exists (first time the Disenchanting tab shows)
    the whole list window holds a protected child, so it can only be shown/hidden out of combat:
    `PLAYER_REGEN_DISABLED` disarms + hides it (reopens after combat); opening it in combat waits for combat
    to end. Before that (e.g. non-enchanters) the window works in combat. Leaving the tab disarms + hides the button.
  - The button only ever targets a carried-bag slot holding a disenchant-marked GUID, and **PreClick re-checks**
    it (same GUID in that slot, still marked, not locked, not casting, no spell cursor up); on any doubt it
    clears the attributes so the click does nothing. **Never relax this**: a wrong target destroys an item.
  - Click registration is the single edge the secure handler acts on (`ActionButtonUseKeyDown`), left button only.
  - **Mail mode** (character doesn't know Disenchant): the button gets **no** secure attributes
    (`Disarm`); its text/enabled state come from `ns.Mailer:ButtonState()`, PreClick sets `clickKind = "mail"`
    and PostClick calls `ns.Mailer:Start()` (insecure code, nothing protected).
  - `SpellStopTargeting` is **protected**: never call it. While a spell cursor is up, the button becomes the
    secure `type=stop` action ("Cancel spell cursor").
  - A mark is removed only when the GUID we cast on has left the carried bags after our click (one-shot).
    Failed/interrupted casts keep it; a permanent error (`ERR_CANT_BE_DISENCHANTED`, skill too low, ...) skips
    that item until the window closes, with a chat note. Pending casts time out after 10s.
  - Disenchantability (`Disenchant.lua`): weapon/armor, quality 2–4, not shirt/tabard/cosmetic, and (at mark
    time) no "Cannot be disenchanted" tooltip line. Enchanting skill is not checked up front (the cast fails, see above).

## Settings panel (`Settings.lua` + `Settings.xml`) — read before touching

- **Pages** = vertical layout **subcategories** (`Settings.RegisterVerticalLayoutSubcategory(category, name)`,
  searchable like the main page; the pattern SkillUpForever / ShortestPathForever / MapWise use on Forever).
  Only the root is passed to `RegisterAddOnCategory`. A plan's settings (its keybind included) go on its own
  page; general ones on the main page. Settings for a page are registered with that page's category
  (`Proxy(page, ...)`). The credit row stays the **last row of the main page**. Without the subcategory API
  (`Page()` fallback) the pages become sections of one long main page. Opening a subpage from code
  (`Settings.OpenToCategory(subcategory:GetID())`) is not used: SkillUpForever notes the client may refuse it
  on Forever; `ns.OpenSettings` opens the main page (works).
- The keybind row is a custom template created with `Settings.CreateSettingInitializer`, pattern copied from
  LFGForever (works on this client). **Taint rules**: custom row templates inherit no Blizzard *row*
  template/mixin and declare no XML scripts; never use `CreateKeybindingEntryInitializer` (taints the
  settings search and Blizzard's keybinding page). Buttons only through `ns.CreateSettingsButton` (Support.lua), never
  `CreateSettingsButtonInitializer(..., true)` or `AddSearchTags`: those taint every search in the Options. An option that
  depends on another one never gets `SetParentInitializer`: the search reads that field of every row it finds, and it runs on
  every letter, so typing the "d" of "discord" was enough for `ADDON_ACTION_FORBIDDEN ... IsUserOAuthed()` (seen in the game,
  2026-12-30). `Indent`, `AddModifyPredicate` and `AddEvaluateStateCVar` do the same without it.
- **Key capture bug to never reintroduce:** `SetScript("OnKeyDown", ...)` implicitly enables keyboard input,
  so a frame with a permanent OnKeyDown handler swallows *all* keys whenever visible (game "freezes").
  The handler is attached only in `StartCapture` and removed (+ `EnableKeyboard(false)`) in `StopCapture`,
  which also runs on button hide and row release.

## Performance rules

- No BAG_UPDATE listeners, no tickers outside a sale or a deposit.
  (What runs only while the user interacts: minimap button OnUpdate while dragging; the list
  window listens to `BAG_UPDATE_DELAYED`/`GET_ITEM_INFO_RECEIVED` only while shown; the disenchant watcher
  listens to `UNIT_SPELLCAST_*`/`UI_ERROR_MESSAGE`/`CURRENT_SPELL_CAST_CHANGED` only while a cast is pending
  or, after a click, while the Disenchanting tab is shown; the Mailer listens to `BAG_UPDATE_DELAYED` only
  while the mailbox is open and something mailed is on its way; the Auctioneer listens to the auction house's events only while
  it is open; the Auto-plan tab rebuilds its plan on each refresh while
  it shows (the "can be opened" tooltip read is cached per item); the planner's MERCHANT_SHOW handler returns
  at once unless `planOnVendor`; the profession window events return at once unless that window is open, and
  reads are debounced (Retail: one full read per window open).) Bank open/close does nothing without bank marks.
  During a deposit the bank scan reads item IDs only (`GetContainerItemID`); `GetContainerItemInfo` only
  for bank stacks of a stackable item that is waiting to go in.
- The tooltip advice is cached per hovered GUID for 2s (bag tooltips refresh several times a second).
- `ns.FireMarksChanged` is coalesced to one call on the next frame (keypress / selling many items = one refresh).
- Baganator refreshes are requested with `{ RefreshReason.ItemWidgets }` only. The default reasons include
  `Searches`, which re-categorizes + re-layouts the whole category view (a visible hitch on every keypress).
- Each mark set caches its count; every hot path (`IsSlotMarked`, overlays, Baganator widgets, `MERCHANT_SHOW`,
  `BANKFRAME_OPENED`) returns immediately when nothing is marked. Overlays use `ns.GetSlotMark` (one GUID
  lookup for all sets).
- GUID lookups reuse one `ItemLocation` object (`scratchLoc`) and check `GetContainerItemID` first
  (empty slots skip the GUID call).
- Bag overlays piggy-back on Blizzard's own container refresh hooks (`Compat.ForEachBagFrame`: bag
  windows + retail's `ContainerFrameCombinedBags`); no own bag scans.
- Seller builds one `guid → bag*1000+slot` index per tick (`VP:IndexMarkedInBags`) instead of a scan per item.
- Settings rows are built lazily by Blizzard; nothing UI-related is created at load except the hidden
  bind buttons and the event frame. The minimap button is created at `PLAYER_LOGIN` (if enabled); each list
  window (and the secure Disenchant button) on first open.

## Files

| File | Responsibility |
|---|---|
| `Legacy/VendorPlanner/` | Saved-data stub for the old name (see Renamed). Shipped as top-level `VendorPlanner`. |
| `BagPlanner.toc` | Metadata, SavedVariables, supported clients (`## Interface`), load order (Compat → Core → Disenchant → Visuals → Hover → Seller → Depositor → ListWindow → SellList → Auctioneer → AuctionList → DisenchantList → BankList → PlanList → Mailer → Planner → API → Minimap → ChangelogData → Changelog → Support → Settings.xml → Settings.lua). |
| `Compat.lua` | Per-client differences (see Multi-client design), incl. `DEPOSIT_BAGS` (the character bank part of `BANK_BAGS`: what deposits go into), `CreatePanelFrame` (modern `DefaultPanelFlatTemplate` window or classic fallback, used by the list and What's new windows), `CreateTab`/`SetTabText`/`SetTabSelected`/`TabSpacing` (`PanelTabButtonTemplate` tabs or plain buttons), `IsEventValid`, `ShowContextMenu` (MenuUtil or own fallback menu), `PROFESSION_WINDOWS` + `ProfessionWindow(kind)` (Retail `C_TradeSkillUI` / Classic trade skill + craft API). Loaded first; no events, no frames at load. |
| `Core.lua` | DB init/defaults, GUID helpers, `ns.IsCarriedBag`, `MarkSet` + `ns.SellMarks`/`ns.DisenchantMarks`/`ns.BankMarks`/`ns.AuctionMarks`, sale mark API (`VP:Mark/Unmark/Toggle/IsMarked/IsSlotMarked/IndexMarkedInBags`), `VP:FindInBags/Prune/ClearAll`, `MarkSet:Restore` (Undo), `ns.RealmKey`/`ns.CharKey`, `ns.GetSlotMark`, event bus (`ns.RegisterEvent`), `ns.OnMarksChanged`, slash commands (`ns.RunCommand`). |
| `Disenchant.lua` | No frames/events: `ns.KnowsDisenchant`, `ns.GetDisenchantMode/SetDisenchantMode/GetDefaultDisenchantMode`, `ns.IsDisenchantEnabled` (mode ≠ off), `ns.IsTradableOnly`, `ns.IsBagItemMailable(bag, slot, link)` / `ns.IsItemMailable(link, guid)` (bound state via `C_Item.IsBound`, else the bind type), `ns.IsBagItemAuctionable` / `ns.CheckAuctionable` (mark-time validate), `ns.IsDisenchantableLink` (quick) / `ns.CheckDisenchantable` (mark-time validate), Auctionator prices `ns.GetDisenchantValue` / `ns.GetAuctionPrice`, `ns.GetAdvice`, `ns.GetBagAdvice` (bag item, this character's view: tradable mode → soulbound = vendor; 4th return `bound`), `ns.GetDisenchantBreakdown` (reads Auctionator's internal disenchant tables defensively: Classic `Constants.DisenchantingProbability`, Retail `Enchant.DE_TABLE`; any surprise = no breakdown). |
| `Visuals.lua` | Tooltip lines (`ns.DecorateTooltip`: marked line, hint, disenchant breakdown, advice; `ns.DecorateItemTooltip`: breakdown + advice on every other item tooltip), coin / Disenchant-icon / bank-purse (`ns.BANK_ICON` = `Interface\Minimap\Tracking\Banker`) overlay on Blizzard bag buttons, Baganator corner widgets `vendorplanner_marked` + `vendorplanner_disenchant` + `bagplanner_bank` + `bagplanner_auction`. |
| `Hover.lua` | Item tooltip routing (bag item in `GameTooltip` vs any other item), hover state, four scoped override bindings (`ns.SyncBinding`; the disenchant one only while planning is on, the bank and auction ones only for a carried item), `ns.ToggleHoveredAuction` / `ns.ToggleHovered` / `ns.ToggleHoveredDisenchant` / `ns.ToggleHoveredBank` (at the bank: deposits at once). |
| `Seller.lua` | Merchant session / selling loop (sale marks only). |
| `Depositor.lua` | Bank session / deposit loop (bank marks only; see Deposit safety). `ns.Depositor:Start(manual)`, `:IsRunning()`, `:OnItemMarked()`. |
| `ListWindow.lua` | `ns.ListWindow`: the one list window, a tab per mark set (`:AddTab(spec)`, `:Open(key)`, `:Toggle(key)`, `:Summary(key)`). Rows `Nx [icon][link] value` + total, vertical resize, width grows to fit the tabs (at least 360), saved position (`db.listWindow`, `db.listTab`), right-click unmark, bag events only while shown, combat rule for secure tabs. Tab spec fields documented in the file header (`valueOf` optional, `totalText`; header `indent` / `foldable` / `folded`, entry `dim`, row checkboxes: `checkable` / `isChecked` / `onCheck` / `checkTooltip`). |
| `SellList.lua` | Vendoring tab spec (`ns.ToggleSellList`, `ns.ToggleListWindow`, `ns.GetSellSummary`). |
| `Auctioneer.lua` | Prices, searches and posting for the auction marks (see Auction safety): `ns.Auctioneer` `:Groups()` (listings with price / source / state), `:NextStep(groups)`, `:LookUp()`, `:ListNext(shown, byWheel)`, `:SetPrice`, `:ListAnyway`, `:LookUpAgain`, `:CancelConfirm`; `.Price` and `.Cheapest` are pure. The small `BagPlannerAuctionButton` below the auction house window. |
| `AuctionList.lua` | Auctions tab spec (`ns.ToggleAuctionList`, `ns.GetAuctionSummary`): rows, right-click menu, price popup `BAGPLANNER_AUCTION_PRICE`, the one button (look up / list / set a price / confirm; at a mailbox: mail). |
| `DisenchantList.lua` | Disenchanting tab spec (`ns.ToggleDisenchantList`, `ns.GetDisenchantSummary`), the secure Disenchant button (built the first time the tab shows) + cast watcher (see Disenchant safety). |
| `Mailer.lua` | Mailing to the disenchanter and the auction character (see Mail safety): `ns.GetDisenchanter/SetDisenchanter`, `ns.GetAuctioneer/SetAuctioneer` (per realm), `ns.Mailer:Start(route)`, `:StartAll()`, `:ButtonState(route, n)`, `:OtherRecipient(route)`, `:IsRunning()`, the buttons below the mail window (`BagPlannerMailButton`, `BagPlannerAuctionMailButton`, children of `SendMailFrame`, built at the first `MAIL_SHOW`), arrival auto-marking. |
| `BankList.lua` | Banking tab spec (`ns.ToggleBankList`, `ns.GetBankSummary`): no value column, Deposit button (ordinary, not secure). |
| `Planner.lua` | Auto-plan rules + engine (requirements 24–26): `ns.PLAN_RULES` (the one rules table), `ns.PlanQualityText`, `ns.OnPlanRulesChanged`, `ns.Plan.Build()` (entries with action / value / note / detail / group / change, `byGUID`, `stats`), `.Apply(quiet, maxSellValue)`, `.UndoCount(plan)`/`.Undo()`, `.AuctionVerdict(price, base, count)` / `.AuctionBase(...)` (the limits, also used by Auctioneer.lua), `.SkipForNow/.KeepThisOne/.Unskip(guid)`, `.IsSkippedForNow/.IsKeptOne/.IsSkipped`, `.ClearSkips()`, `.SkipCounts(plan)`, `.KeepState/.ToggleKeep/.IsKept(itemID)`, `.ClearKeepList()`, `.ProfessionSummary()`/`.ForgetProfessions()`, profession learning. No frames. |
| `API.lua` | `BagPlanner.API.v1`, what other addons may use (see Public API). No events, no frames. |
| `PlanList.lua` | Auto-plan tab (requirements 23, 27, 28): uses the list window's `collect` / header rows (indent) / `coversList` hooks; notices, Kept groups, right-click menu, Undo button; Rules view built from `ns.PLAN_RULES` plus the "Left out of the plan" block; popup `BAGPLANNER_CLEAR_KEEPLIST`; `ns.TogglePlanList`. |
| `Minimap.lua` | Minimap button (`ns.UpdateMinimapButton`): left = list window (last tab), Ctrl = Disenchanting tab (shown when planning is on), Alt = Banking tab, right = settings, Shift = what's new, drag = `db.minimapAngle`. |
| `Settings.xml` / `Settings.lua` | Row templates + mixins, settings category + its pages (Vendoring, Auction house, Disenchanting, Banking, Auto-plan), `ns.OpenSettings`. |

Logo (`tools/make_logo.py`): a slightly tilted clipboard with a sell-list (two ticked boxes = marked items, one empty) and a
cat-eared gold coin in front (vendor money), sparkle top-right.

Shared state lives on the addon namespace `ns`; `_G.BagPlanner` exposes the `VP` API.

## Saved data

- `BagPlannerDB` (account): `keybind` (string, `""` = disabled), `deKeybind`, `bankKeybind`, `ahKeybind`, `autoSell`, `announce`, `sellTradeable`, `autoDeposit`, `announceDeposit`, `ahUndercutType` (`"fixed"`/`"percent"`), `ahUndercutGold`/`Silver`/`Copper`, `ahUndercutPercent`, `ahDuration` (1/2/3 = 12/24/48 hours), `announceAuctions`, `showOverlay`, `showHint`, `showAdvice`, `showBreakdown`, the Auto-plan rules (`plan*`, see `ns.DEFAULTS` / requirement 24; `planKeepList[itemID]`), `planReagents` (`[charKey][profession][itemID] = true`, requirement 29), `showMinimap`, `showWhatsNew`, `deMailTo` and `aucMailTo` (`[realm] = name`);
  data: `deMailed` (`[guid] = { itemID, link, to, from, at, kind }`, items mailed for disenchanting or, with `kind = "auction"`, for the auction house, on their way);
  UI state (no settings row): `planHelpSeen` (Auto-plan's "how it works" line dismissed), `minimapAngle`, `listWindow`, `listTab` (`"sell"`/`"auction"`/`"disenchant"`/`"bank"`/`"plan"`), `changelogWindow`, `lastSeenVersion`, `whatsNewTurnedOn` (`showWhatsNew` was turned on once for existing players).
- `BagPlannerCharDB` (per character): `marks[guid]` (for sale), `deMarks[guid]` (for disenchanting),
  `bankMarks[guid]` (for the bank) and `aucMarks[guid]` (for the auction house), all `{ itemID, link, count, markedAt, auto, by }` (`auto` = Auto-plan's mark, `by` = the addon that set it through the API); `planSkip[guid] = time`; `disenchant` (nil = automatic, else `"all"`/`"tradable"`/`"off"`, see requirement 9).
  `link`/`count` are display-only (refreshed when listing/selling/depositing); the GUID key is the source of truth.
- A new setting goes on the page it belongs to: `Proxy(page, ...)` in Settings.lua.

## Slash commands

`/bplan` or `/bagplanner` → list window (last tab; also `window`) · `settings`/`config`/`options` (settings) · `vendor` (Vendoring tab) · `auction`/`auctions`/`ah` (Auctions tab) · `disenchant`/`de` (Disenchanting tab) · `bank` (Banking tab) · `changelog` (what's new) · `kofi` (the Ko-fi link) · `sell` (at vendor) · `deposit` (at the bank) · `mail` (at a mailbox, both kinds) · `mailto Name` (disenchanter on this realm; `none` clears) · `ahto Name` (auction character, same) · `plan` (Auto-plan tab) · `plan apply`/`apply` (apply the plan) · `plan undo`/`undo` (undo the last Apply) · `prune` (all sets; needs bank open, or `prune force`) · `clear` (all sets).

## Taint

Only insecure frames and hooks, with one exception: our **own** secure Disenchant button (`DisenchantList.lua`), whose
attributes are set out of combat only; the player's click performs the protected cast. `SpellStopTargeting` is protected.

## Testing without the game

An offline harness with a stubbed API can load all of the addon's Lua files in TOC order (the bundled Lua of the VS Code Lua extension,
`lua-language-server.exe <script>`, runs it; only Changelog.lua doesn't compile there, as that Lua is newer than the game's). `tools/test_auto_plan.py` (needs `lupa`) checks that Auto-plan never changes a mark the player made: v1.9.0-beta1 went out without that rule, cut out by accident with other code. Run it after every change in `Planner.lua` and before every release. `tools/test_api.py` tests the public API (needs `lupa`). What to test in the game is in [RELEASING.md](RELEASING.md).
