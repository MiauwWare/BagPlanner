# Releasing BagPlanner

How to publish a new version to CurseForge (and GitHub Releases). Written for both humans and AI
assistants: follow the steps in order.

Publishing is automatic once a version tag is pushed: the GitHub Action in
`.github/workflows/release.yml` checks the changelog, then runs the
[BigWigsMods packager](https://github.com/BigWigsMods/packager), which zips the addon, uploads it to
CurseForge for **WoW Forever and Retail** (one file, tagged with every client on the TOC's
`## Interface:` line) and creates a GitHub release.

- Repository: https://github.com/MiauwWare/BagPlanner
- CurseForge project id: `1844528` (in `BagPlanner.toc` as `## X-Curse-Project-ID`)

> **AI assistants:** pushing a tag publishes to every player (a beta tag: to every tester). Never create or push a release tag, and never
> push to `main`, without the user's explicit go-ahead for that specific version. Prepare everything (steps
> 1–4), show the user what will be released, and ask before step 5.

---

## Quick reference

```sh
# on main, everything for the release merged and tested
#  1. CHANGELOG.md: rename "## Unreleased" to "## v1.2.0 (2026-12-24)"
python tools/make_changelog.py            # regenerate ChangelogData.lua
python tools/make_changelog.py --check    # must print nothing and exit 0
git add CHANGELOG.md ChangelogData.lua
git commit -m "Release v1.2.0"
git tag -a v1.2.0 -m "v1.2.0"
git push origin main
git push origin v1.2.0                    # this starts the release
```

---

## 1. Pick the version number

Tags look like `vMAJOR.MINOR.PATCH`, e.g. `v1.2.0`. The tag becomes the version players see in game
(`## Version: @project-version@` is filled in from the tag when the addon is packaged).

| Change | Bump | Example |
|---|---|---|
| Bug fixes only | PATCH | `v1.1.0` → `v1.1.1` |
| New features, nothing removed | MINOR | `v1.1.1` → `v1.2.0` |
| Breaking change (saved data reset, removed feature) | MAJOR | `v1.2.0` → `v2.0.0` |

Never reuse a version that was already published. Existing tags: `git tag`.

**Beta versions** (`v1.9.0-beta1`) only go to testers: see [Beta versions for testers](#beta-versions-for-testers).
Any other tag name fails the release, and tags containing `-alpha` are skipped.

## 2. Get the code onto `main`

Releases are made from `main`. Merge any feature branch first:

```sh
git checkout main
git pull
git merge <feature-branch>
```

## 3. Test in game

Test on **both** clients: `_forever_/Interface/AddOns/BagPlanner` and `_retail_/Interface/AddOns/BagPlanner`
(copy the folder, or link it: `mklink /J` from an admin prompt). `/bplan help` prints which client the
addon thinks it is on. `/reload`, and check at least:

- [ ] No Lua errors on login or `/reload` (turn on `/console scriptErrors 1`).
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
- [ ] `/bplan changelog` shows the new notes correctly.
- [ ] Esc > Options > AddOns > BagPlanner opens, with the Vendoring / Disenchanting / Banking pages below
      it; searching "sell" / "keybind" / "bank" finds the settings on every page; typing in the search box
      works (no key swallowing).
- [ ] Enter combat while hovering a bag item: the key keeps its normal function.
- [ ] Anything specific to the changes in this release.
- [ ] Retail only: an item in the reagent bag is marked and sold; the coin icon shows in the combined
      bags view; `/bplan prune` at the bank keeps marks on items in the bank and warband bank; items
      marked for the bank go to the character bank, also with the warband bank tab selected.

## 4. Update the changelog

`CHANGELOG.md` is the **only** place release notes are written. It is shown on CurseForge *and* in the
in-game What's new window (through the generated `ChangelogData.lua`).

1. Rename the `## Unreleased` heading to the version and today's date:

   ```markdown
   ## v1.2.0 (2026-12-24)
   ```

   The heading must match the tag **exactly** (including the `v`, and `-beta1` for a beta).
2. Read the notes as a player would: short, what changed for *them*. Group them under `### New`,
   `### Improved`, `### Fixed` or `### Removed` (these get colors in game). Supported formatting:
   `-` bullets (indent 2 spaces to nest), paragraphs, `**bold**`, `` `code` ``.
   **Make it look nice, every release** (also for a beta):
   - Every note under New has a fitting icon in `tools/whats_new_icons.json` (`"note-name-with-dashes": <icon file ID>`;
     `--check` fails without one).
   - Everything new that is nice to see gets a picture: `media/whats-new/<note-name-with-dashes>.jpg`, 1024x512 or 512x256.
     Take a screenshot in game of just that feature, with nothing private (names, chat) in view, and cut it to twice as wide as
     high. Keep the list below up to date, so the next one is quick. If this addon gets many pictures, copy BetterTransmog's
     `tools/WhatsNewShots.lua` (takes them by itself) and `tools/whats_new_pictures.py` (cuts them).
   - How each picture was made: *(none yet)*
   - `python tools/make_changelog.py` lists the New notes that have no picture. New pictures show in game after a full restart.
3. Regenerate and verify:

   ```sh
   python tools/make_changelog.py
   python tools/make_changelog.py --check
   ```

   `--check` exits with an error if `ChangelogData.lua` is out of date. Never edit `ChangelogData.lua`
   by hand.
4. If something works differently now, update `docs/GUIDE.md`. The README only changes for a big new feature.
5. Optional: `/reload` in game and look at `/bplan changelog`.
6. Commit both files:

   ```sh
   git add CHANGELOG.md ChangelogData.lua media tools
   git commit -m "Release v1.2.0"
   ```

## 5. Tag and push (this publishes)

```sh
git tag -a v1.2.0 -m "v1.2.0"
git push origin main
git push origin v1.2.0
```

Push the tag by name. `git push --follow-tags` only pushes *annotated* tags, so a plain `git tag v1.2.0`
would never reach GitHub, and nothing would be published.

## 6. Check that it went out

1. GitHub → **Actions** → the *Release* run for the tag must be green
   (or `gh run list --workflow release.yml` / `gh run watch`).
2. CurseForge project → **Files**: the new file is there with game versions for **both** WoW Forever
   and Retail, and the changelog is shown. Files can take a few minutes to be approved and appear.
3. GitHub → **Releases**: a release for the tag with the zip.
4. Optional: install the CurseForge zip in a clean AddOns folder and log in. The version in game (and in
   the What's new window, All versions > "Installed:") must be the tag.

After the release, new work goes under a fresh `## Unreleased` heading at the top of `CHANGELOG.md`.

---

## Beta versions for testers

A beta is a real upload to CurseForge, but only players who chose beta versions for this addon get it.
Everyone else stays on the last stable version. Use it for anything you want tested before it goes out.

**1. Publish a beta.** Commit the work with its notes under `## Unreleased`. Leave that heading as it is: the
workflow puts the beta's name there in the zip. Then:

```sh
python tools/make_changelog.py            # regenerate ChangelogData.lua, commit it if it changed
python tools/make_changelog.py --check    # must print nothing and exit 0
git push origin main
git tag -a v1.9.0-beta1 -m "v1.9.0-beta1"
git push origin v1.9.0-beta1
```

The number is the version it will become, plus `-beta1`. A beta can also be tagged on a feature branch that
is not merged yet (push the branch instead of `main`).

**2. Testers find something.** Fix it, commit, and tag `v1.9.0-beta2`, then `-beta3`, ... Never move or reuse a
beta tag. There is no need for a stable patch version.

**3. All good: release it.** Follow the normal steps from step 4: rename `## Unreleased` to
`## v1.9.0 (date)`, commit, tag `v1.9.0`. The notes cover everything since the last stable version. Testers
get it too, because it is newer than the last beta. Don't change the beta's file type to *Release* on the
website instead: players would then have a version called `-beta2`.

**A stable fix while a beta is running.** `main` then has unreleased work, so start from the last stable tag:

```sh
git checkout -b hotfix v1.8.0
# fix it, add "## v1.8.1 (date)" at the top of CHANGELOG.md, run tools/make_changelog.py, commit
git tag -a v1.8.1 -m "v1.8.1"
git push origin hotfix v1.8.1
git checkout main
git merge hotfix                          # keep "## Unreleased" above "## v1.8.1", run make_changelog.py
```

Then publish a new beta: the fix is now the newest file, so testers may have been moved to it.

**What testers do** (once per addon):

- CurseForge app: My Addons, open the addon's menu, set its release type to **Beta**, then update.
- WowUp: right-click the addon > **Channel** > **Beta**.
- By hand: the zip of the *Pre-release* on the GitHub releases page.

In game, the What's new window (All versions > "Installed:") shows which beta they run. Ask for it in every report.
To go back, set it to Release/Stable and reinstall. A beta can change saved settings, so a tester who wants to
be safe first copies the game's `WTF` folder.

---

## Troubleshooting

**"Check tag name" failed.** The tag is not `vX.Y.Z` or `vX.Y.Z-beta1`. Nothing was published: delete it
(`git tag -d <tag>`, `git push origin :refs/tags/<tag>`) and push the right one.

**"Check in-game changelog" failed.** Its log says why:

- *ChangelogData.lua is out of date*: run `python tools/make_changelog.py`, commit.
- *newest heading is 'Unreleased' / 'v1.1.9' but the release tag is 'v1.2.0'*: fix the heading in
  `CHANGELOG.md`, regenerate, commit.

Then move the tag to the fixed commit (nothing was published, so this is safe):

```sh
git tag -d v1.2.0
git push origin :refs/tags/v1.2.0
git tag -a v1.2.0 -m "v1.2.0"
git push origin main
git push origin v1.2.0
```

**Packager failed uploading to CurseForge.** Usually the API token: create a new one at
https://legacy.curseforge.com/account/api-tokens and update the repository secret `CF_API_KEY`
(GitHub → Settings → Secrets and variables → Actions). Then re-run the failed job in GitHub Actions.

**"Check supported clients in TOC" failed.** The `## Interface:` line in `BagPlanner.toc` lost its
Forever (16xxx) or Retail (12xxxx) number. Put it back (see Supported clients).

**"Check legacy stub TOC" failed.** `Legacy/VendorPlanner/VendorPlanner.toc` must have exactly the same
`## Interface:` line as `BagPlanner.toc`. Copy it over. (An out-of-date stub isn't loaded by the game, and
players' VendorPlanner marks and settings stop being imported.)

**File shows the wrong game version on CurseForge**, or the packager log says
`No CurseForge game version match for "…"`: the interface number on the TOC line is not one CurseForge
knows yet (the packager then uses the closest older one). Usually fine for a new PTR build; otherwise
correct the number.

---

## Supported clients

One TOC, one zip. `BagPlanner.toc` lists every client it supports on one line:

```
## Interface: 120107, 120105, 16001
```

| Number | Client | CurseForge game version |
|---|---|---|
| `12xxxx` | Retail (Midnight) | WoW Retail |
| `16xxx` | WoW Forever | WoW Forever |

**When a client patches**, its interface number changes and players on that client see the addon as
*out of date* until a release carries the new number. Get the current number in game:

```
/dump select(4, GetBuildInfo())
```

Add it to the line (keep the previous one while a patch rolls out, or for a live PTR), test on that client,
and release a patch version. Remove numbers that are no longer live. **Change both TOCs**: `BagPlanner.toc`
and `Legacy/VendorPlanner/VendorPlanner.toc` (the stub for the old name; CI checks they match).

Client-specific code lives only in `Compat.lua` (see AGENTS.md > Multi-client design).

**A broken version went out.** Don't delete or reuse the version: fix the problem and release the next
patch version (e.g. `v1.2.1`). If needed, mark the bad file as archived on CurseForge.

---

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
4. Before releasing, test the import (step 3 list) with real VendorPlanner data: a character with marks
   logs in → marks and settings are there, one chat line; `/reload` → still there, no line; a second
   character → its own marks came along; old full VendorPlanner folder left in place → it gets turned off (for that character)
   with a chat line.

## One-time setup (already done)

Only needed again for a new repository or a new CurseForge project.

1. Create the CurseForge project and put its id in `BagPlanner.toc`: `## X-Curse-Project-ID: <id>`.
2. Create a CurseForge API token: https://legacy.curseforge.com/account/api-tokens
3. In the GitHub repository: Settings → Secrets and variables → Actions → new secret `CF_API_KEY` with
   that token. (The GitHub release uses the built-in `GITHUB_TOKEN`; nothing to set up.)
4. `.pkgmeta` controls the zip: files in its `ignore` list (docs for developers, `docs/`, `tools/`, `art/`,
   `.github/`) are not shipped. Add new developer-only files there.
