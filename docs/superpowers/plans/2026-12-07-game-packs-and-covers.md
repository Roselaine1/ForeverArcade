# Game Packs, Covers and Cover Shelf Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace one-addon-per-game with letter packs, add cover art (local pictures plus libretro downloads), a one-click "Update my games" that writes straight into AddOns, and an in-game cover shelf with search and an A–Z strip.

**Architecture:**
- **Converter page.** Pure functions go in the page's CORE section, so Node tests can `eval` them, as `tests/convert_node.js` already does. The page UI wires them to folder pickers, `fetch` and the File System Access API.
- **Addon.** `scanGames` in `UI/Main.lua` reads pack TOC metadata. A new `UI/Shelf.lua` draws a virtualized cover grid on the TV screen in place of the button list.

**Tech Stack:**
- Page: vanilla JS in one HTML file.
- Addon: Lua 5.1 (WoW).
- Tests: Node 22, Python with lupa (wowmock) and Playwright with headless Chromium.

**Spec:** `docs/superpowers/specs/2026-12-07-game-packs-and-covers-design.md`

## Global Constraints

- **Lua 5.1:** no bit ops, no empty `;` statements, no `goto`.
- **CLAUDE.md:**
  - No game files, box art or `.lua` SavedVariables in the repo.
  - Tests use public test ROMs and homebrew, plus pictures the tests make themselves. Downloads are faked, apart
    from one text game list.
  - The page runs nothing it downloads.
  - After editing the converter, run `python3 tools/sync_converter.py`.
  - Fetch and rebase before pushing, and never force-push.
- **Pack folders:**
  - Names: `ForeverArcade_Games_<L>` (NES) and `ForeverArcade_SNES_<L>`. `L` is A–Z, or `0` for anything else.
  - Files: `<Folder>.toc`, `<id>.lua` and `Covers/<id>.tga`.
  - TOC lines: `## X-FA-Pack: 1`, `## X-FA-Count: n` and `## X-FA-G<k>: <id>|<system>|<cover 0/1>|<title>`.
- **Ids:** an id is the CRC32 of `info.data` as today, as 8 lowercase hex digits.
- **Cover texture:** 256×256 24-bit uncompressed TGA, with the top-left origin flag set. The picture is fitted,
  keeping its proportions, into the top-left 192×256 area on the colour (16,16,20). The shelf uses texcoords
  0..0.75 × 0..1.
- **libretro:**
  - Game lists: `https://raw.githubusercontent.com/libretro/libretro-database/master/metadat/no-intro/<System Name>.dat`
  - Box art: `https://raw.githubusercontent.com/libretro-thumbnails/<Repo>/master/Named_Boxarts/<escaped>.png`
  - Name listing: `https://api.github.com/repos/libretro-thumbnails/<Repo>/git/trees/master`, then the
    `Named_Boxarts` subtree.
  - Escaping: the characters `&*/:`<>?\|"` become `_`.

## Review Focus

1. **A title with no letters,** or one that starts with a digit or a non-ASCII character, goes to the `0` pack,
   and the shelf's `#` button finds it.
2. **Two files with the same contents:** one game is kept, and the page reports the skipped duplicate.
3. **An old single-game folder and a pack holding the same id:** the shelf shows the game once and loads it from
   the pack.
4. **The search box:** typing in it never reaches the emulator or WoW key bindings, and Escape clears it without
   closing the TV.
5. **Writing into AddOns:** only folders whose names match the pack pattern are removed. A folder like
   `ForeverArcade_GamesX` or `ForeverArcade_Games_AB` is left alone.

---

### Task 1: Pack and title functions in the converter's CORE

**Files:**
- Modify: `ForeverArcade ROM Converter.html` (the CORE section)
- Test: `tests/test_packs_node.js` (new)

**Interfaces (produces):**
- `faDisplayTitle(t) -> string`: moves a trailing ", The" or ", A" to the front.
- `faSortKey(t) -> string`: lowercase, with a leading "the " or "a " dropped.
- `faLetter(t) -> 'A'..'Z'|'0'`
- `faPackFolder(system, letter) -> string`
- `faBuildPacks(games) -> {files:[{path,data}], packs:[{folder,count}], skipped:[{file,reason}]}`
  - Each game is `{file, title, system, data, cover?:Uint8Array}`.
- `faZipBlobParts(files) -> BlobPart[]`: the same zip bytes as `faZip`, but returned as parts.

- [ ] **Step 1: Write the failing tests.** They cover:
  - "Legend of Zelda, The" → display "The Legend of Zelda", letter "L".
  - "1942" → "0". "ßeta" → "0".
  - The TOC lines for 2 games in one pack.
  - The `<id>.lua` content holds `ForeverArcade_ROMS["<id>"]`.
  - A duplicate id is skipped, with the reason "same game as <file>".
  - With a cover, `X-FA-G` carries a `1` and a `Covers/<id>.tga` file is written.
  - NES and SNES with the same letter go to different folders.
  - Concatenating `faZipBlobParts` gives the same bytes as `faZip`.
- [ ] **Step 2:** Run `node tests/test_packs_node.js`. Expected: FAIL, because the functions aren't defined.
- [ ] **Step 3: Implement.** `faBuildPacks` reuses `faLuaString` and `faCleanTitle`. Within a pack, games are
  sorted by `faSortKey`.
- [ ] **Step 4:** Run `node tests/test_packs_node.js`. Expected: `PACKS OK`.
- [ ] **Step 5:** Commit.

### Task 2: Covers, matching and libretro lookup in CORE

**Files:**
- Modify: the page's CORE section
- Test: `tests/test_covers_node.js` (new)

**Interfaces (produces):**
- `faCoverTga(rgba, w, h) -> Uint8Array`
  - The input is RGBA pixels already scaled to fit within 192×256.
  - The output is a 256×256 TGA of 196,626 bytes: an 18-byte header, then 256*256*3.
- `faCoverFit(w, h) -> {w,h}`: the size that fits inside 192×256.
- `faNameKey(name) -> string`: drops the extension, lowercases, turns libretro's special characters into `_`
  and collapses spaces.
- `faMatchCover(gameFile, pictures) -> picture|null`
  - `pictures` is a list of `[{name, ...}]`.
  - Tries an exact `faNameKey` match first, then a match on titles with tags removed.
- `faParseDat(text) -> Map(crcUpper -> name)`
- `faLibretroLookup(dat, data, system) -> name|null`: tries the whole-file CRC, then, for NES, the CRC without
  the 16-byte header.
- `faThumbEscape(name) -> string`
- `faThumbUrl(system, name) -> string`
- `faPickThumb(title, names) -> name|null`: the region preference is USA, then World, then Europe, then any.
- `FA_LIBRETRO = {NES:{dat, repo}, SNES:{dat, repo}}`

- [ ] **Step 1: Write the failing tests.** They cover:
  - The TGA header bytes are `[0,0,2,...,0,1,0,1,24,0x20]` and the file length is right.
  - A red 2×1 input gives pixels (0,0) and (1,0) as BGR `0,0,255`, and (2,0) as the background.
  - Fitting: 600×800 → 192×256, and 800×600 → 192×144.
  - Matching:
    - `Metal Gear (USA).nes` matches `metal gear (usa).PNG`.
    - `Q*bert (USA).nes` matches `Q_bert (USA).png`.
    - `Metal Gear (USA) (Rev 1).nes` matches `Metal Gear.jpg` by title.
  - A DAT parsed from a three-entry made-up text, looked up both with and without the header.
  - `faPickThumb('Game', ['Game (Europe)','Game (USA)'])` gives `'Game (USA)'`.
  - The escaping example `Q*bert's` becomes `Q_bert's`.
- [ ] **Step 2:** Run `node tests/test_covers_node.js`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it again. Expected: `COVERS OK`.
- [ ] **Step 5:** Commit.

### Task 3: Converter page UI: folder, covers, online lookup, Update my games, zip fallback

**Files:**
- Modify: the page's HTML, CSS and UI script
- Test: `tests/test_converter_page.py` (rewritten for the new flow)

**Interfaces:**
- Consumes everything from Tasks 1 and 2.
- The UI script exposes `window.faTest = {setFetch, setDirs}` for tests. `setDirs` takes faked directory handles.

- [ ] **Step 1: Rewrite the Playwright test.** It must cover:
  - The games-folder input, with a nested temp folder holding test ROMs and a made-up PNG cover.
  - The cover column shows a thumbnail.
  - Online covers with a faked `fetch` that serves a made-up DAT, a PNG and a 404. The statuses read "found",
    "no cover found" and "couldn't download".
  - The zip has packs, TOCs and a TGA.
  - The covers zip is offered.
  - Update my games with faked handles. The writes land in the fake AddOns folder, a stale `ForeverArcade_Games_Q`
    folder is removed, and `ForeverArcade_GamesX` and `ForeverArcade_Games_AB` are kept.
  - The partial-pick warning shows.
  - A real `file://` fetch of libretro's NES game list gives status 200.
- [ ] **Step 2:** Run it. Expected: FAIL, because the new controls are missing.
- [ ] **Step 3:** Implement the UI, then run `python3 tools/sync_converter.py`.
- [ ] **Step 4:** Run it. Expected: `CONVERTER PAGE TEST PASSED`.
- [ ] **Step 5:** Commit.

### Task 4: Sound pack folder named from the title

**Files:**
- Modify: `converter/snessound.js`, then sync
- Test: `tests/soundpack_node.js`, or an assertion added to `tests/test_packs_node.js`

**Step:** When `st.addon` matches `^ForeverArcade_(Games|SNES)_`, the folder is
`'ForeverArcade_' + faSlug(st.title) + '_Sound'`. Otherwise it stays as today. Test RED, then GREEN, then commit.

### Task 5: Addon reads packs

**Files:**
- Modify: `UI/Main.lua` (`scanGames`, `romRecord`)
- Modify: `tests/fa_env.py` (load every Lua file a pack's TOC lists)
- Test: `tests/test_packs_wow.py` (new)

**Interfaces (produces):**
- `scanGames()` returns games shaped `{addon, title, id, system, cover = path|nil, letter, sortKey}` and a list
  of `legacy` folders that duplicate a pack id.
- `FA.ScanGames` is exposed for tests.

- [ ] **Step 1: Write the failing test.** Packs are made with Node from public test ROMs, plus one old-style
  folder that duplicates an id. The test checks:
  - The titles are listed once each, in sort-key order.
  - The cover path is `Interface\\AddOns\\ForeverArcade_Games_N\\Covers\\<id>.tga`.
  - Starting a game loads only its pack.
  - `legacy` holds the duplicate's folder.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it, and `tests/test_wow.py` too. Expected: both pass.
- [ ] **Step 5:** Commit.

### Task 6: Cover shelf UI

**Files:**
- Create: `UI/Shelf.lua`, added to the TOC before `UI/Main.lua`
- Modify: `UI/Main.lua` (the library area uses the shelf)
- Modify: `tests/wowmock.lua` (EditBox methods if missing)
- Test: `tests/test_shelf.py` (new)

**Interfaces (produces):**
- `FA.NewShelf(parent, onPick) -> shelf` with these methods:
  - `shelf.setGames(list, legacy)`
  - `shelf.filter(text)`
  - `shelf.jump(letter)`
  - `shelf.visibleTiles() -> n`
  - `shelf.first() -> index`
  - `shelf.search`, which is the EditBox

- [ ] **Step 1: Write the failing test.** With 120 made-up games set directly on the shelf, check that:
  - Only the visible rows of tiles exist (at most 4 × 4).
  - The mouse wheel moves `first`.
  - `filter('meta')` narrows the list.
  - `jump('M')` scrolls to the first M game.
  - Letters with no games are dimmed.
  - A tile without a cover shows the cart texture with the title.
  - Clicking a tile calls `onPick` with that game.
  - Escape in the search box clears it and keeps the library open.
  - The old-folders notice shows its count.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement. Wire it in Main, replacing `libScroll`, `libList` and `libButtons`. Keep `libEmpty`.
- [ ] **Step 4:** Run the shelf test and `tests/test_monitor.py`, `tests/test_wow.py` and `tests/test_volume.py`.
  Expected: all pass.
- [ ] **Step 5:** Take a screenshot with the shelf (homebrew plus made-up covers) for Rose, then commit.

### Task 7: Docs, version, full suite, release

- [ ] Update `README.txt`, the instructions on the converter page and `DEVNOTES.md` for the new flow.
- [ ] Bump `## Version` to 1.10.0.
- [ ] Run the full suite: nestest, mappers, test_wow, test_monitor, test_volume, test_art, test_mock_layout,
  test_cpu_jit, test_snes_idle, test_line_cache, test_snes_linecache, the converter tests and the new tests.
- [ ] Run `git status`: no games or art.
- [ ] Fetch, rebase and `git -c push.negotiate=true push origin main`, then confirm the v1.10.0 release.
