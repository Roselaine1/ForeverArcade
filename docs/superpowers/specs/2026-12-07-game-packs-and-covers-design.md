# Game packs by letter, cover art and the cover shelf: design

Date: 2026-12-07. Author: Rose Laine (decisions), Claude (write-up; its own calls are marked *Claude's call*).

## Why

Rose has hundreds of NES games. Today the converter page makes one addon folder per game, so a 500-game
library means 500 `ForeverArcade_<Title>` folders in AddOns and a 500-button list on the TV. She wants to point
one tool at her games folder, have everything land in a few tidy folders, and browse her games by their cover art.

## What Rose decided

- **One folder per letter.** Games are grouped by the first letter of their title, so that's about 27 folders instead of 500.
  Picking a game loads only its letter's folder, with a short pause.
- **The converter page does it, not a Python script.** It gets a "Choose your games folder" button that searches
  every subfolder. (Rose was told a Python script would be a second copy of the converter and would need Python
  installed. She went with the page.)
- **Covers come from libretro's box-art collection on GitHub, or from pictures she supplies.**
  - A "Find covers online" button fetches box art from the libretro-thumbnails repos, the same collection
    RetroArch uses. (Rose asked for this after first being told the page would stay offline.)
  - Her own pictures, matched by name, win over downloaded ones.
  - Games with neither get a plain label.
- **The "Your games" screen becomes a cover shelf (option A):** a grid of covers with titles under them, plus a
  search box and an A–Z strip.

```
 Your games      [search...]
 # A B C D ... M ... Z
 ┌───┐ ┌───┐ ┌───┐ ┌───┐
 │   │ │   │ │   │ │   │
 └───┘ └───┘ └───┘ └───┘
 Mach  Mega  Metal Mike
```

## Goals

- One page run turns a whole folder tree of games and pictures into one zip of letter packs.
- AddOns holds at most one folder per letter per system, plus the sound packs that exist today.
- Picking a game still loads only a small part of the library, never the whole thing.
- Covers show on the shelf without loading any game data.
- Existing saves, save states and SNES learned notes keep working. They're keyed by the game id (CRC32 of the ROM),
  and that id doesn't change.
- Browsing 500 games stays quick: search, jump to a letter, smooth scrolling.

## Non-goals

- Downloading anything except at Rose's click, and downloading anything but pictures and libretro's game lists.
- A Python version of the converter.
- Deleting old folders automatically, whether from the page, the .bat or the addon.
- Unloading a letter after play. WoW can't unload addons; memory is freed at logout or `/reload`, as today.

## Anti-goals (would count as failure even if it works)

- Any game data loading when the shelf opens, or a freeze when scrolling past covers.
- A rebuild silently dropping games from the list. This could happen if only some files are chosen and a
  letter pack gets replaced by a smaller one, with no warning.
- Lost saves after switching to packs.
- Breaking the CLAUDE.md rules:
  - The page goes online only when "Find covers online" is clicked, and it never runs anything it downloads.
  - Nothing runs on its own.
  - No game files or box art go in the repo.
  - Tests use only public test ROMs and homebrew, plus covers the tests make themselves. Downloads in tests are
    faked, and Claude never fetches box art itself.

## Constraints (from WoW and the project)

- WoW only finds addon folders directly inside AddOns, never in subfolders.
- `LoadAddOn` loads every file an addon lists, and the addon stays loaded until logout or `/reload`.
- New addon folders and new files need a full WoW restart. A `/reload` doesn't find them.
- Lua 5.1: no bit ops and no empty `;` statements.
- Textures are TGA, as in `Media/`. Paths look like `Interface\\AddOns\\<Folder>\\...`.
- `.gitignore` already covers `ForeverArcade_*` folders. The new pack names start with `ForeverArcade_`, so they stay
  out of the repo.

## Approaches considered

1. **Grouping.**
   - **One folder per letter (chosen).** About 27 folders, a short load when a game is picked, easy to find a game by
     letter. Letters aren't evenly sized: "S" may hold 60 games.
   - **One single folder.** The tidiest option, but picking any game loads all of them: an estimated 50–100 MB and
     several seconds' freeze, kept in memory until logout.
   - **Packs of about the same size, named by range ("A–Bo").** Loads are more even, but adding games reshuffles
     which pack a game lives in.
2. **The tool.**
   - **The converter page (chosen).** There's one converter to maintain, nothing to install, and it already runs offline.
   - **A Python script.** It would duplicate the converter (mapper and chip checks, encoding), and Rose would need
     Python installed.
3. **Covers.**
   - **libretro's box art, fetched by the page when Rose clicks (chosen by Rose),** plus pictures she supplies.
   - **Pictures she supplies only.** This was the first proposal: an offline page, but Rose would have to gather
     hundreds of pictures herself.
   - **Clone the libretro-thumbnails repo with GitHub Desktop and point the page at it.** This needs no download
     code, but the repo also holds title screens, logos and snapshots: far more to download and store than the
     few hundred covers she needs.
   - **A cover drawn for each game.** Rejected: drawn covers wouldn't look like her games.

## The design

### Pack folders (*Claude's call*: names and layout)

- NES games go in `ForeverArcade_Games_<L>` and SNES games in `ForeverArcade_SNES_<L>`. `<L>` is `A`–`Z`, or `0`
  for titles that start with a digit or symbol.
  - Systems are kept apart so an NES pick never loads large SNES games.
  - A folder is made only for a letter that has games.
  - These names can't clash with old single-game folders, because `faSlug` never makes an underscore.
- Each pack folder holds:
  - `<Folder>.toc`, with `LoadOnDemand: 1` and `Dependencies: ForeverArcade`.
  - One `<id>.lua` per game, in today's `ForeverArcade_ROMS[id] = {...}` format, so `romRecord` stays the same.
  - `Covers\<id>.tga` for each game that has a picture.
- **The game list lives in the pack's TOC,** so the main addon can list games without loading any pack:
  - `## X-FA-Pack: 1`
  - `## X-FA-Count: <n>`
  - `## X-FA-G<k>: <id>|<system>|<cover 0/1>|<title>`, one line for each k from 1 to n.
  - Titles are already cleaned of `|`, `"`, `\` and newlines by `faCleanTitle` and capped at 60 characters.
  - Fallback if the real client turns out to limit these fields: a small index file that loads with the main addon.
- **Letter and sort order** (*Claude's call*):
  - The display title moves a trailing ", The" or ", A" to the front, so No-Intro's "Legend of Zelda, The" shows
    as "The Legend of Zelda".
  - Sorting and the letter ignore a leading "The " or "A ", so that game sorts and files under L.

### Covers

- **Matching.** For each game file `X.nes` or `X.sfc`, the page looks for a picture named `X` with any image extension
  (png, jpg, jpeg, webp, bmp, gif):
  - anywhere under the chosen games folder, or
  - in an optional second "Choose a covers folder" pick.
  - Names are compared case-insensitively, after replacing the characters RetroArch turns into `_` (`&*/:`<>?\|`).
  - If there's no exact match, the page compares titles with the bracketed tags removed.
  - In the page's table, each row shows the matched thumbnail. Clicking it picks a different picture for that game.
    This is how phone photos with names like `IMG_1234.jpg` get used.
- **Find covers online** (a button on the page, used only when clicked):
  1. **Identify each game by its contents, not its file name.**
     - The page downloads libretro's game list for each system it needs from the libretro-database repo:
       `metadat/no-intro/Nintendo - Nintendo Entertainment System.dat` (about 3 MB) and the SNES one.
     - It looks up each game's CRC32 (the game id) to get the official name, e.g. "Metal Gear (USA)".
     - This works even when a file is named `mg.nes`.
     - The NES list has entries both with and without the 16-byte header. If the whole-file CRC isn't listed,
       the page tries the CRC without the header too.
  2. **Download that game's box art** from
     `https://raw.githubusercontent.com/libretro-thumbnails/<Repo>/master/Named_Boxarts/<Name>.png`.
     - `<Repo>` is `Nintendo_-_Nintendo_Entertainment_System` or
       `Nintendo_-_Super_Nintendo_Entertainment_System`.
     - In `<Name>`, the characters `&*/:`<>?\|"` are replaced with `_` (libretro's naming rule).
     - raw.githubusercontent.com allows these downloads from a local page: it answers
       `access-control-allow-origin: *`, checked 2026-12-07.
  3. **Fallback for games not in the list** (hacks, homebrew, odd dumps):
     - The page fetches the list of box-art names once per system from the GitHub API (one request).
     - It matches by title with tags removed, preferring (USA), then (World), then (Europe), then any.
     - If that list can't be fetched, these games are skipped.
  4. **Rose's own pictures always win.** Downloads only fill games that have no picture of hers.
  5. **Speed and errors** (*Claude's call*):
     - Downloads run a few at a time and show progress.
     - A failed download is retried once, then marked "couldn't download" in the table.
     - A missing picture is marked "no cover found".
     - Nothing stops the zip from being built.
  6. **Keeping covers for next time** (*Claude's call*):
     - A "Save these covers" button downloads `ForeverArcade Covers.zip`: the found pictures as PNGs, named like
       her game files.
     - Unzipped into her games folder, they're matched locally on the next rebuild, with no re-download.
  7. **Titles** (*Claude's call*): when a game is identified, its title in the table becomes the official name
     with tags removed, unless Rose has already edited that title.
- **Texture** (*Claude's call*): a 256×256 TGA (24-bit, uncompressed).
  - The picture is fitted, keeping its proportions, into the top-left 192×256 (3:4 portrait) area on a dark
    background.
  - 3:4 suits boxes and cartridge photos alike, and 192 px stays sharp on Rose's 4K TV.
  - That's about 192 KB per cover, roughly 100 MB for 500 games.
- **No picture:** the shelf draws the cartridge art already in the addon (`Media/Console/cart.tga`) with the title
  written on it. No file is made.

### One click: "Update my games" (added 2026-12-07 at Rose's request: "so I don't have to go through multiple steps")

In Edge and Chrome, which have the File System Access API, the page writes straight into AddOns:

1. **First time.**
   - Rose picks her games folder (read and write) and her AddOns folder (read and write).
   - The page checks that the AddOns folder holds `ForeverArcade\ForeverArcade.toc`, and refuses with a plain
     message if it doesn't.
   - Both folder handles are kept in the page's IndexedDB.
   - If the browser won't keep them, Rose simply picks the folders again each time.
2. **Every time, one button: "Update my games".**
   - The browser asks to confirm access to the two folders.
   - The page reads the whole games folder, including subfolders, and identifies the games.
   - It downloads missing covers. There's a "Find covers online" checkbox, on by default and remembered.
   - It writes the letter packs into AddOns and saves the downloaded covers as PNGs into a `Forever Arcade covers`
     subfolder of the games folder.
   - It shows a summary: games added, covers found, any problems, and "Restart WoW to see them".
3. **What it may change in AddOns** (*Claude's call*):
   - Only folders named exactly `ForeverArcade_Games_<L>` or `ForeverArcade_SNES_<L>`.
   - Each pack it builds replaces that folder's old contents.
   - A pack folder for a letter that no longer has games is removed.
   - Nothing else in AddOns is touched, including old single-game folders and sound packs.
4. **No partial-pick risk here:** this path always uses the whole remembered games folder.
5. **Fallback for Firefox, or if Rose declines folder access:** the folder picker (`webkitdirectory`), the zip
   and the covers zip, as described below.

### The converter page

- **New primary control: "Choose your games folder"** (`<input webkitdirectory>`). Dragging a folder onto the drop
  zone also works.
  - It searches every subfolder for `.nes .sfc .smc .swc .fig` files and for pictures.
  - The table works as it does today (titles stay editable), plus the cover column.
- **The output is always letter packs.** The one-folder-per-game output goes away.
- **The same game twice** (two files with the same contents, so the same id): the page keeps the first one and
  lists the skipped duplicate.
- **Partial picks get a warning.** If files are chosen one by one rather than as a folder, the page warns:
  "Each letter is rebuilt from what you choose. Choose your whole games folder, or games missing from this pick
  will drop off your list."
- **Instructions on the page** (and in README) say:
  - Keep all games in one folder.
  - Rebuild from the whole folder whenever you add games.
  - Unzip over the old packs, replacing files.
  - Restart WoW.
- **Big batches** (*Claude's call*):
  - Conversion yields to the page between games and shows progress.
  - The zip is assembled as a `Blob` of parts rather than one big array, so hundreds of games don't need two
    full copies in memory.
- **Sound packs:** SNES sound packs are named from the game title (`ForeverArcade_<Slug>_Sound`) instead of from
  the game's addon folder, because several games now share one addon folder. Packs already built under the old
  name keep working, since they're found by their `X-FA-Sound` id, as today.

### In game: the cover shelf

- **`scanGames`** reads both kinds of folder:
  - Packs, through `X-FA-Pack`, `X-FA-Count` and `X-FA-G<k>`.
  - Today's single-game addons (`X-FA-Game`), so nothing breaks before Rose rebuilds.
  - The same id in both: the pack wins.
  - Each game records its folder and whether it has a cover.
- **The shelf:**
  - A grid four covers wide, with the title under each cover (at most two lines, then "…").
  - SNES games carry a small "SNES" tag, as today.
  - **Only the visible rows of tiles exist.** They're reused as you scroll, so 500 games never means 500 frames
    or 500 textures (*Claude's call*).
  - Mouse wheel and the scroll bar both work.
- **Search box:**
  - It filters by title as you type, case-insensitive, matching anywhere in the title.
  - Escape clears it.
  - While it has focus, typing doesn't reach WoW or the emulator.
- **A–Z strip:**
  - `#` then A–Z. Letters with no games are dimmed.
  - Clicking a letter scrolls to its first game, and clears the search first.
- **Picking a game** loads its pack (`LoadAddOn`), then plays it by id, as today.
- **Old single-game folders:** if any are found, one quiet line under the shelf says: "N old single-game folders
  can be deleted from AddOns (they're in the letter packs now)." Hovering shows their names. The addon never
  deletes anything.

### Tests (all with public test ROMs, homebrew and pictures the tests make themselves)

- **Converter (Node or headless browser):**
  - A folder tree with nested subfolders turns into the right packs and TOC lines.
  - Letters follow the title rules ("The", ", The", digits → `0`).
  - Covers are matched by exact name, by RetroArch-style name and by tag-stripped title.
  - The TGA header and size are right, and proportions are kept.
  - The partial-pick warning shows.
  - The sound pack name comes from the title.
  - Ids equal today's CRC32 ids.
  - Find covers online is tested with a faked `fetch`, using a made-up game list and made-up pictures:
    - Lookup by CRC, with and without the header.
    - Name escaping.
    - The title fallback and its region preference.
    - Retry then "couldn't download".
    - Her own pictures winning over downloads.
    - Title replacement that respects her edits.
    - The covers zip.
  - One real check from a local (`file://`) page in headless Chromium: downloading libretro's NES game list works.
    That list is text, not art.
- **Addon (wowmock):**
  - `scanGames` reads packs and old folders, and removes duplicates.
  - The shelf creates only visible tiles.
  - Search and the A–Z strip filter and scroll correctly.
  - Picking a game loads only its pack.
  - The old-folders notice appears.
  - The mock gains `GetAddOnMetadata` for any `X-` field and an `EditBox` if it lacks them.
- **Screenshot** of the shelf with homebrew titles and made-up covers, for Rose to look at.
- **To check by Rose:** Update my games on her real library: covers found, packs written, and WoW lists them.
- One real check in headless Chromium: the File System Access API and IndexedDB exist on a `file://` page.
  The folder pickers can't be driven headless, so the write path is tested with a faked directory handle.
- **To check in real WoW** (the mock can't prove these):
  - A cover shows before its letter has loaded.
  - 40+ `X-FA-G` lines in one TOC are all read.

## Left to the builder

The exact sizes and spacing of tiles on the TV screen, the dimming style of the A–Z strip, the wording of the
page's progress text, and how the page's table lays out the cover column.
