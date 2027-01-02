# Releasing BagPlanner

The steps are the same for all of Miauwware's addons: the `wow-addon-release` skill. This file has what is special about
BagPlanner.

| | |
|---|---|
| Repository | https://github.com/MiauwWare/BagPlanner |
| CurseForge project | 1844528, the one that was VendorPlanner |
| Games | WoW Forever and Retail, one zip with two addons in it: `BagPlanner` and `VendorPlanner` (only takes over old data) |

## Test in the game

On top of the checks for every addon, which are in the skill:

- [ ] Hover a bag item, press the keybind: it is marked (coin icon, tooltip line); press again: unmarked.
- [ ] Mark several items, visit a vendor: everything marked is sold, chat summary is correct.
- [ ] Buy back a sold item: it is **not** sold again at the next vendor.
- [ ] `/reload` keeps the marks.
- [ ] Minimap button: left-click BagPlanner window, Ctrl-click Disenchanting tab, Alt-click Banking tab,
      right-click settings, Shift-click what's new, drag works.
- [ ] BagPlanner window: both tabs (counts on the tabs, switching, the tab is remembered), rows, icons,
      total, resize, right-click to unmark. Disenchant planning off: no Disenchanting tab.
- [ ] Disenchantable bag item tooltip: the materials (amount, chance, value) and the expected value.
- [ ] The same disenchant info on items outside the bags: trade window (both sides), profession
      window, loot window, mail, merchant, an equipped item, a quest reward and a chat link.
- [ ] Bank: hover a bag item, press the bank key (N): purse icon + tooltip line. Open the bank: the
      marked items go in (a stackable one onto a matching bank stack), chat summary is correct, the marks
      are gone. Mark an item while the bank is open: it goes in at once. Full bank: items stay marked,
      chat note. Auto-deposit off: Banking tab's Deposit button and `/bplan deposit` work.
- [ ] BagPlanner window with all three tabs: they fit (the window widens), rows use the full width.
- [ ] Esc > Options > AddOns > BagPlanner opens, with the Vendoring / Disenchanting / Banking pages below
      it; searching "sell" / "keybind" / "bank" finds the settings on every page; typing in the search box
      works (no key swallowing).
- [ ] Enter combat while hovering a bag item: the key keeps its normal function.
- [ ] Retail only: an item in the reagent bag is marked and sold; the coin icon shows in the combined
      bags view; `/bplan prune` at the bank keeps marks on items in the bank and warband bank; items
      marked for the bank go to the character bank, also with the warband bank tab selected.

- [ ] `tools/test_auto_plan.py` passes. In the game: mark a gray item for the bank (N), Auto-plan tab, Apply: it is still marked for
      the bank, and the tab says "marked by you".
- [ ] Auction house: mark with `G` (icon, tooltip line), open the auction house, look up the prices, list two items by click
      and one by mouse wheel: the prices are right, the marks are gone, one chat line when you leave.

More to try for the part you changed:

- **Marking and selling**: split a stack and mark one half, mark one of two identical items, `/reload` then vendor, buy back a
  sold item (must not be sold again), enter combat while hovering (the key works as usual again), open the settings and type
  normally.
- **Disenchanting** (enchanter + Auctionator): advice line on a green (also outside the bags: trade window, profession window,
  loot, chat link), `X` marks (icon, sale mark swapped), the Disenchanting tab's button disenchants one per click and drops the
  mark, an item needing more skill is skipped with a note, sort bags while the list is open (button re-targets), enter combat
  with the list open (closes, reopens). Non-enchanter (default Tradable only): advice on BoE greens, none on soulbound ones
  (bags, equipped, BoP loot), `X` refuses soulbound.
- **Mail**: set the name, Send Mail tab → button below the mail window mails (>12 items = two mails), marks gone; enchanter takes
  them out (also with a mail addon's Open All) → marked + chat line at close; unknown name → items back in the bags, still marked;
  item on cursor / attachments in the form → refused with a note.
- **Bank**: `N` marks (purse icon, other mark swapped), open the bank → marked items go in (stackables onto a matching bank stack),
  chat summary; mark one while the bank is open → goes in at once; bank full → items stay marked + note; auto-deposit off → Deposit
  button / `/bplan deposit`; hover a bank item → no `N` binding; drag an item while the deposit runs (not disturbed); Retail:
  nothing goes to the warband bank.
- **Auction house** (both games): an item nobody sells (last known price, or the price popup); an item that brings too little
  is skipped, each right-click choice works; a second copy of an item just listed gets the same price, not a lower one; two
  stacks of one material, one marked; close the auction house halfway, what wasn't listed stays marked; list a marked item by
  hand in Blizzard's window, its mark goes; an unusual price, the button asks and the wheel doesn't answer; an item on the
  cursor, nothing is listed. Auction character: mail from another character (with disenchant marks too: two buttons, and
  `/bplan mail` sends both), marked again on arrival.
- **Public API**: run `tools/test_api.py` (simulated game). In the game, with an unmarked green item in the first slot of the backpack:
  `/dump BagPlanner.API.v1.Mark("Test", 0, 1, "disenchant")` gives `true`, the item has the Disenchant icon and the tooltip line
  "Marked by Test"; the same with an item you marked yourself for sale gives `false` and "you marked it yourself".
- **Settings**: the pages show under BagPlanner, search finds options on each page, the four keys refuse each other's key.
  List window: five tabs fit (window widens), rows follow the width.
- **Auto-plan** (Auctionator scan): the tab groups the bags with reasons, Kept unfolds; Apply marks the gold-bar rows (coin /
  Disenchant icons, tooltip "Planned by Auto-plan"); Apply again = "follow the plan"; turn a category off → its auto marks show under
  No longer planned and Apply removes them; manual marks show as "marked by you" and are never changed; unmark an auto mark with the
  key → "you unmarked it", right-click → planned again; right-click → keep list (every copy, other characters too); equipment set
  item, possible upgrade, hearthstone / tools, quest items kept; Rules view and the settings page change the same values (child rules
  grey out); plan at the vendor on → opening a vendor plans and sells; with a vendor limit, pricier stacks wait (chat line).
- **Auto-plan, leaving out and undo**: untick a planned row (stays faded, "n of m" in the header, Apply skips it), group checkbox, +/-
  folding on every group, quality menu in the Rules view, gold + silver boxes on one row, the "how it works" line (gone after Apply or
  a click); right-click menu (Skip for now → gone after /reload; Keep this one → survives; Always keep → every copy, other character;
  an auto-marked item loses its mark at once); Undo after Apply (also a moved mark sell → disenchant goes back); a clam / lockbox kept;
  a cloth piece isn't "possible upgrade" for a mail wearer; open a profession window → its materials kept (Rules view lists the
  profession), an alt's too; minimum profit + AH cut shown in row tooltips; Kept groups fold; notices without Auctionator / before a
  scan.

## Pictures

How each picture in the What's new window was made, so that the next one is quick:

| Picture | How it was made |
|---|---|
| `sell-on-the-auction-house` | **Still to take**: `/bplan shots sell`, at the auction house, with 3 or more different items you can auction and a cheap one. It marks them for the picture and unmarks them again; nothing is listed |
| `auto-plan-picks-items-for-the-auction-house` | **Still to take**: `/bplan shots plan`, with 2 or more items that Auto-plan puts up for auction and 2 that it sells |

v1.9.0-beta1 and v1.9.0-beta2 went out without these two (the user's choice, 2027-01-02). Both have to be done before v1.9.0.
beta1 was untested in the game; of beta2 only the fix was tested there (Auto-plan leaves your own marks alone), not the auction house.

Before v1.9.0, take the note *Auto-plan leaves your own marks alone again* out of the changelog: only v1.9.0-beta1 had that bug.

No picture for "Mail it to your auction character": one button, the sentence says it.

## Renaming VendorPlanner to BagPlanner (one time, by hand)

The code side (stub, import, packaging) is in the repository: see AGENTS.md > Renamed. Outside it:

1. **CurseForge** (project `1844528`, keep it; do not create a new project): project settings → rename the
   title to *BagPlanner*, update the summary and description (mention "formerly VendorPlanner", so search
   still finds it). The URL slug can stay; old links keep working.
2. **GitHub** (done): the repository is now `MiauwWare/BagPlanner`; GitHub redirects the old URLs. Other
   clones: `git remote set-url origin https://github.com/MiauwWare/BagPlanner`. Never create a new repo
   named `VendorPlanner` under the account: that would break the redirect.
3. **Local dev folders** (done here): the addon folder must be named `BagPlanner` (it must match `BagPlanner.toc`). To
   test the import, also put the stub at `AddOns/VendorPlanner` (copy `Legacy/VendorPlanner`, or link it).
4. Before releasing, test the import with real VendorPlanner data: a character with marks
   logs in → marks and settings are there, one chat line; `/reload` → still there, no line; a second
   character → its own marks came along; old full VendorPlanner folder left in place → it gets turned off (for that character)
   with a chat line.
