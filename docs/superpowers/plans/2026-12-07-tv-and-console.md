# The TV Standing on a Console: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Forever Arcade's small template window with the Tides Aloft monitor standing on an
original console deck, with themed controls and an animated cartridge, as version 1.7.0.

**Architecture:**
- **The window.** `ForeverArcadeFrame` stays the one window: 256x240 units holding the picture.
  Its scale makes one game pixel n physical pixels.
- **New files.** `UI/Monitor.lua` draws the casing around it (Tides Aloft code, adapted).
  `UI/Console.lua` draws the deck below it, with its parts and the cartridge animation.
  `UI/Menu.lua` is the right-click menu.
- **`UI/Main.lua`** keeps the emulation loop, library and input, and wires actions to the new
  parts.
- **Art.** The casing art is copied from Tides Aloft. The deck art is drawn by a Python script.

**Tech Stack:** WoW: Forever Lua 5.1 frame API; Python 3 + Pillow for the art; lupa + a
geometry-aware WoW mock for the tests.

**Spec:** `docs/superpowers/specs/2026-12-07-tv-and-console-design.md`

## Global Constraints

- **Interface:** 16001/16002. Lua 5.1, no bit ops. `SetResizeBounds` may be missing.
- **No frame-rate cost.** No `OnUpdate` on the casing or console, except while an effect
  (power or cartridge) plays. The display text changes only on events or every 2 s.
- **Sharp picture.**
  - The window scale is always a whole n physical pixels per game pixel ("fill" is not offered).
  - Casing edges are rounded to whole physical pixels.
- **System name:** plain shorthand "NES" / "SNES" only. No Nintendo logos or look-alike console
  shapes.
- **Keys:** F5 save, F9 load, F11 full screen, while the game has the keyboard. Esc, combat
  release and click-to-play are unchanged.
- **Saved settings** in `ForeverArcadeDB`:
  - `casing`: beige, charcoal, black or off; default beige
  - `scanlines`
  - `effects`: default true
  - `fullscreen`
  - `pixelScale`: "auto" or a number
  - `winPos`

  `scale` and `pos` are no longer used.
- **Dev folders and tests.** New dev-only folders go in `.gitattributes` as `export-ignore`.
  Tests use only public ROMs.
- **Version:** 1.7.0.

## Review Focus

1. **A small screen or small UI scale** (1366x768, UI scale 0.64): the window must still fit on
   screen, with the casing and console shrunk together, not cut off. Test in Task 3.
2. **Picking a new game while a cartridge animation or the power-on effect is still running:**
   the old game must not start; the last pick wins. Test in Task 5.
3. **Turning effects off, or full screen, mid-animation:** the game starts straight away and the
   cartridge sits in place. Test in Task 5.
4. **Light-gun aim after resizing with the grip or in full screen:** it must hit the right game
   pixel. Test in Task 5.
5. **Entering combat during the cartridge animation:** keys are not captured afterwards (the game
   still starts). Test in Task 5.

---

### Task 1: Geometry-aware WoW mock and screenshot renderer

**Files:**
- Modify: `tests/wowmock.lua`: real anchors, sizes and scales.
- Create: `tests/wowshot.py`: draws the mocked UI to a PNG.
- Create: `tests/test_mock_layout.py`

**What the mock adds:**
- `UIParent` and screen size:
  - Screen size comes from `MOCK.screen = {pw, ph, uiScale}`, using WoW's rule: UIParent's
    effective scale is uiScale, and its size is (768 * pw / ph, 768) / uiScale units.
  - One unit at effective scale 1 is ph/768 physical pixels.
  - `GetPhysicalScreenSize()` returns pw, ph.
- Frame scale: `GetEffectiveScale()` is the product of `_scale` up the parent chain.
- Anchors:
  - `SetPoint` stores the anchor (the relative frame defaults to the parent).
  - `SetAllPoints`, `GetLeft/GetRight/GetTop/GetBottom/GetCenter` and `GetWidth/GetHeight` resolve
    anchors in screen space, divided by the frame's effective scale.
  - Two-point anchors set the size.
- Other API: frame strata and level, `SetHitRectInsets`, `SetClampRectInsets`,
  `SetResizeBounds`, `StartMoving`, `SetAlpha/GetAlpha`, `SetFont`, `SetTextColor`,
  `SetJustifyH`, `SetDrawLayer` and `IsMouseOver` are stored, or simple no-ops.

**Interfaces (produces):**
- `MOCK.setScreen(pw, ph, uiScale)`.
- `MOCK.rect(obj)` returns `left, bottom, width, height` in physical pixels.
- `wowshot.render(L, path, region=None)` returns a PIL image of every shown texture and font
  string. It sorts by strata, frame level, draw layer, sublevel, then creation order. It loads TGAs
  from the addon folder (`Interface\AddOns\ForeverArcade\` maps to the repo root) and applies tex
  coords, vertex colour, alpha and ADD blend. Mask strips (`Media\masks`) are drawn as their
  8 bits.

- [ ] **Step 1: Write the failing tests** in `tests/test_mock_layout.py`:
  - `test_scale_chain`: a child of a frame with scale 2 under UIParent at uiScale 0.75 has
    effective scale 1.5.
  - `test_anchor_resolution`: at 1920x1080 and uiScale 1, take a 100x50 frame with scale 2 at
    `TOPLEFT, UIParent, TOPLEFT, 10, -20`. It has `GetLeft() == 10` and
    `GetTop() == 768/2 - 20`, and `MOCK.rect` gives width 200 * 1080/768 = 281.25 and left
    20 * 1080/768 = 28.125.
  - `test_all_points_across_scales`: a frame at scale 1 with `SetAllPoints(f2)`, where f2 has
    scale 3, covers the same physical rect as f2.
- [ ] **Step 2:** Run `python3 tests/test_mock_layout.py`. Expected: assertion failures.
- [ ] **Step 3:** Implement the mock geometry and `wowshot.render`.
- [ ] **Step 4:** Run `python3 tests/test_mock_layout.py` and expect PASS.
  `python3 tests/test_wow.py /tmp/fa_addons` must still pass, with the zapper test using the real
  geometry (fix its expected aim through `MOCK.rect`).
- [ ] **Step 5:** Commit: "Tests: WoW mock with real layout and a screenshot renderer".

### Task 2: Casing and console art

**Files:**
- Create: `Media/Monitor/`. Copy `TidesAloft/Bezel/{beige,charcoal,black}_{tl,tr,top,left,right,bl,br,bottom,plate}.tga`,
  `led.tga` and `scanlines.tga` (Rose's own art).
- Create: `tools/build_console_art.py`, which writes `Media/Console/`.
- Create: `tests/test_art.py`

**Interfaces (produces), texture files in `Media/Console/`:**
- **Per colour** (`<c>` is beige, charcoal or black; 2 texels per design unit):
  - `<c>_deck`: a 3-slice strip, left cap | middle | right cap. The deck body is 92 units high,
    with the top band and the groove at 40.
  - `<c>_button_up`, `<c>_button_down`: a 30x13 face with its label area below, 32x28 in all.
    The label is drawn by a font string, not baked in.
  - `<c>_turbo_off`, `<c>_turbo_on`, 32x28.
  - `<c>_port`: a socket 18x14 with its number area, 26x28.
  - `<c>_slot`: a slit 172x9.
  - `<c>_display`: a window frame 184x34 with a dark glass inside.
- **Shared:**
  - `cart`: the shell, 160x90, with the label recess at y 22-56 left blank for the title text.
  - `plug_pad`, `plug_gun`: a plug with its cable hanging down, 20x30. The gun plug is orange.
  - `knob_on`, `knob_off`: 24x24, with the pointer up or at its lowest.
- **Layout constants** are written to `UI/ConsoleArt.lua` as `FA.CONSOLE_ART = {deckH = 92, ...}`
  by the script, so the art and code agree.

- [ ] **Step 1: Write the failing test** `tests/test_art.py`. Every path in
  `FA.CONSOLE_ART.files` and every `Media/Monitor` piece must exist, with power-of-two sides,
  32-bit RGBA and 2048 or less per side. `tools/build_console_art.py` must run twice with
  byte-identical output (deterministic noise seed).
- [ ] **Step 2:** Run `python3 tests/test_art.py`. Expected: FAIL (missing files).
- [ ] **Step 3:** Copy the casing and write `tools/build_console_art.py`. Plastic colours:
  - beige (178,170,148), top band (204,196,172)
  - charcoal (72,74,78) / (92,94,98)
  - black (34,35,37) / (52,53,56)

  Add the casing's fine grain noise, a 1-unit highlight on top edges and a soft shadow under
  raised parts.
- [ ] **Step 4:** Run `python3 tools/build_console_art.py && python3 tests/test_art.py`. Expected:
  PASS. Also make a contact-sheet PNG of every part in each colour and check it by eye.
- [ ] **Step 5:** Commit: "Art: monitor casing from Tides Aloft, console deck art".

### Task 3: UI/Monitor.lua (casing, scale, power, full screen)

**Files:**
- Create: `UI/Monitor.lua`, adapted from TidesAloft `UI.lua` lines 2335-2700 and `Bezel.lua`.
- Create: `tests/test_monitor.py`

**Interfaces (produces):**
- `FA.NewMonitor(main, opts) -> M`. `opts` has:
  - `db` (the saved settings)
  - `extraBottom` (the console height below the chin, in design units; 0 when no console)
  - `minWidth` (the design width the console needs)
  - `onPower()` (called after the switch-off effect)
  - `onKnob()`
  - `onMenu(owner)`
- `M.apply()`:
  - picks n (biggest whole size that fits, or `db.pixelScale`) and the casing scale (bz, shrunk
    when 256*n/bz < minWidth);
  - sets `main:SetScale`, lays out the casing, and sets the hit and clamp insets (casing plus
    `extraBottom`);
  - returns `n, b` (b = main units per design unit).
- `M.layoutHook = function(n, b) end`: called at the end of every `apply`, for the console.
- `M.setLED(state)`: "play" (green), "pause" (amber) or "off" (dim).
- `M.crt(off, done)` plays the 0.45 s off or 0.35 s on effect; `M.busy()` is true while it
  plays.
- `M.setScanlines(on)` and `M.setKnob(on)`.
- `M.setFullscreen(on)` saves and restores `winPos`; the casing is hidden in full screen.
  `M.isFull()`.
- `M.snap()`.
- **Grip:** drag sets `db.pixelScale` to the nearest whole n under the cursor, live.
  A double-click goes back to "auto".

- [ ] **Step 1: Write the failing tests** in `tests/test_monitor.py`. Load the addon into the
  mock at each of (1366,768,1), (1920,1080,1), (2560,1440,1), (3840,2160,1), (1920,1080,0.64) and
  (2560,1440,0.8):
  - `test_whole_scale`: `MOCK.rect(screen)` is exactly 256n x 240n physical px, and its left and
    top are whole numbers.
  - `test_auto_size`: n is 3 at 1080p, 4 at 1440p, 8 at 4K and 2 at 768.
  - `test_fits_on_screen`: the union of the casing, console and screen is inside the physical
    screen.
  - `test_casing_shrinks`: at 768, the console parts don't overlap and are inside the deck
    (needs Task 4; mark it skipped until then).
  - `test_fullscreen`: the screen is centred, the casing is hidden, and on return the window is
    back at the same `winPos`.
  - `test_power`: clicking the power button runs the effect. After 0.5 s of mock `OnUpdate`, the
    window is hidden and the LED was "off" during the effect.
- [ ] **Step 2:** Run `python3 tests/test_monitor.py`. Expected: FAIL (no `FA.NewMonitor`).
- [ ] **Step 3:** Implement `UI/Monitor.lua`, porting `ChooseScale`, `ApplyScale`, `LayoutBezel`,
  the CRT effect and `SetFullscreen`. The texture path is
  `Interface\AddOns\ForeverArcade\Media\Monitor\`. The nameplate is a font string reading
  "FOREVER ARCADE". The knob sits at design x = W - 190, y = chin line 58. Add the file to the TOC
  before `UI\Main.lua`.
- [ ] **Step 4:** Run `python3 tests/test_monitor.py` and expect PASS (except the skipped test).
- [ ] **Step 5:** Commit: "Monitor: Tides Aloft casing, whole-pixel scaling, power, full screen".

### Task 4: UI/Console.lua (deck, parts, display, badge, cartridge animation)

**Files:**
- Create: `UI/Console.lua`
- Modify: `tests/test_monitor.py`

**Interfaces:**
- Consumes: `FA.CONSOLE_ART`, plus `M.layoutHook` and `M.isFull()` from Task 3.
- Produces: `FA.NewConsole(main, M, db) -> C`:
  - `C.on = {}`: Main sets `games`, `reset`, `pause`, `save`, `load`, `turbo` and `port2`.
    Each part calls `C.on[name]()` on click.
  - `C.parts`: named Buttons, for the tests (`slot`, `reset`, `pause`, `save`, `load`, `turbo`,
    `port1`, `port2`).
  - `C.setDisplay(text)` sets the base text. `C.flash(text, secs=2.5)` shows a message, then the
    base text again; in full screen or with the casing off, it goes to an on-screen green
    message at the top left.
  - `C.setBadge("NES" | "SNES" | nil)`, `C.setTurbo(on)`, `C.setPaused(on)` (the pause button
    stays down) and `C.setPort2("empty" | "pad" | "gun")`.
  - `C.setCart(title | nil)` sets the cartridge with no animation. `C.cartTitle()`.
  - `C.insert(title, onLanded)`: the timeline is a 0.15 s fade-in, 80 units above the rest
    position, then a 0.35 s drop (t²), then a 0.08 s clunk (deck and cartridge down 1 physical
    px, plus a WoW click sound). `onLanded()` is called at the end. With effects off or in full
    screen, it calls `onLanded()` at once.
  - `C.eject(onGone)`: a 0.25 s rise of 80 units with fade-out (ease-out).
  - `C.cancel()` stops any animation and leaves the state set by the last call.
  - `C.animating()`.
- **Layout** (design units; deck x 0 = screen left - 30; deck top = screen bottom + 112):
  - The slot sits at deck x 130-302 on the top edge. The cartridge rests with its top 62 units
    above the deck top.
  - The display is at front x 24, y 22.
  - The right-anchored cluster, from the right edge, is: badge (right 24), port2, port1, turbo,
    then the LOAD, SAVE, PAUSE and RESET buttons, at 38 spacing. Centre y is 37.
  - The badge is FRIZQT at 16 units, dark text with a light offset copy (raised look).
  - The display text is ARIALN at 11 units, green (0.35, 1, 0.47).
- **Frame levels** (from the main window's level L): screen holder L+2, cartridge L+5, deck L+6,
  parts L+8, the casing's controls L+60, CRT effect L+80.

- [ ] **Step 1: Write the failing tests**, added to `tests/test_monitor.py`:
  - `test_parts_inside_deck`: at each resolution, every part's rect is inside the deck's rect and
    the parts don't overlap. Un-skip `test_casing_shrinks`.
  - `test_insert_timeline`: drive `OnUpdate` with dt = 0.02:
    - the cartridge's top moves monotonically down to rest;
    - `onLanded` is called once, at 0.58 s ± 0.04;
    - the deck is 1 physical px lower during the clunk and back after.
  - `test_eject_then_insert`: after `C.eject` then `C.insert("B")`, `C.cartTitle()` is "B" and
    the cartridge is at rest.
  - `test_effects_off`: with `db.effects = false`, `insert` lands immediately.
  - `test_flash`: `flash("SAVED")` shows "SAVED", and after 2.6 s it shows the base text again.
- [ ] **Step 2:** Run the tests. Expected: FAIL (no `FA.NewConsole`).
- [ ] **Step 3:** Implement `UI/Console.lua` and add it to the TOC after `UI\Monitor.lua`.
- [ ] **Step 4:** Run `python3 tests/test_monitor.py` and expect PASS.
- [ ] **Step 5:** Commit: "Console: deck, controls, display, badge and cartridge animation".

### Task 5: Menu and Main wiring

**Files:**
- Create: `UI/Menu.lua` (`FA.OpenMenu(owner, entries)`, with MenuUtil or the plain-list fallback
  from Tides Aloft `UI.lua` 4296-4350)
- Modify: `UI/Main.lua`. The window is built with Monitor and Console; the toolbar, the status
  line and the BasicFrameTemplate go.
- Modify: `tests/test_wow.py`. Find controls through `ForeverArcadeFrame.console.parts` instead
  of button text.
- Modify: `tests/test_monitor.py`

**Behaviour in Main:**
- **Picking a game** (`startGame(game)`):
  1. Stop the old game, hide the library, and `C.eject`.
  2. `C.insert(title)`. The machine is created when the insert starts.
  3. On landing:
     - On error: `C.eject`, flash "BAD CARTRIDGE", and print the error to chat.
     - Otherwise: set the badge, `M.crt(false)`, then run.
  4. A newer pick bumps a counter, so a stale callback does nothing.
- **Display base text:**
  - no game: "NO CARTRIDGE"
  - paused: "PAUSED"
  - keyboard not captured: "CLICK SCREEN TO PLAY"
  - captured: "PLAY <speed>%"
  - for 3 s after the keyboard is captured: "ESC RELEASES KEYS"
- **Flashes:** "SAVED", "LOADED", "NO SAVE YET", "COMBAT: KEYS RELEASED" (also printed to chat),
  "TURBO ON/OFF", "2 PLAYERS", "1 PLAYER", "LIGHT GUN" and "BAD CARTRIDGE".
- **Port 2** cycles empty, pad, then gun (NES only), and back to empty.
- **Knob:** mute and unmute; `/arcade sound` uses it.
- **Menu entries:**
  - casing colour (Beige, Charcoal, Black, Off)
  - Scanlines, Effects, Full Screen
  - picture size (Auto, 1x up to the largest that fits)
  - Two Players, Light Gun (NES)
  - Drums (NES), Show Controls (prints the binds)
  - Hide Minimap Button
- **The library** gets `SetScale` so its effective scale equals UIParent's, and `SetAllPoints` on
  the screen holder.
- **Keys:** F5, F9 and F11 are handled in `OnKeyDown` while the keyboard is captured.
- **The power button** hides the window (the existing `OnHide` pauses and saves). Reopening
  plays the power-on effect.

- [ ] **Step 1: Write the failing tests**:
  - In `tests/test_wow.py`:
    - replace text lookups with `C.parts`;
    - assert the display reads "SAVED" after save and "NO SAVE YET" when loading with no state;
    - the badge is "SNES" during the SNES runs;
    - the cartridge title equals the game title.
  - In `tests/test_monitor.py`:
    - `test_fast_repick`: pick A, then B before A lands. Only B's machine runs, and A's
      `OnUpdate` never steps.
    - `test_combat_during_insert`: `PLAYER_REGEN_DISABLED` mid-insert; after landing, the
      keyboard is not captured and the game runs.
    - `test_zapper_aim`: at n = 2, 3 and 4 and in full screen, put the cursor at the physical
      centre of game pixel (50, 40). `nes.zapper.x, y == 50, 40`.
    - `test_hotkeys`: F5 saves, F9 loads, and F11 toggles full screen; none of them propagate.
    - `test_menu_entries`: every entry's `fn` runs without error, and the casing colour changes
      the texture paths of the casing and the deck.
    - `test_effects_toggle_mid_insert`: switching effects off mid-insert lands at once.
- [ ] **Step 2:** Run both tests. Expected: FAIL.
- [ ] **Step 3:** Implement `UI/Menu.lua` and the `UI/Main.lua` changes. Add `UI\Menu.lua` to the
  TOC before `UI\Main.lua`.
- [ ] **Step 4:** Run `python3 tests/test_monitor.py` and
  `python3 tests/test_wow.py /tmp/fa_addons`. Expected: PASS.
- [ ] **Step 5:** Commit: "Main: drive the TV and console; right-click menu; F5/F9/F11".

### Task 6: Screenshots, version, docs, release

**Files:**
- Create: `tests/shots_monitor.py`. It renders, with `wowshot`:
  - an NES homebrew (nes15) and an SNES homebrew (a PeterLemon demo) in all three colours at
    1080p;
  - the no-cartridge state;
  - a mid-insert frame;
  - full screen;
  - 768p.
- Modify: `ForeverArcade.toc` (`## Version: 1.7.0`), `README.txt` (header and how-to-use),
  `DEVNOTES.md` (the UI section) and `README.md`.

- [ ] **Step 1:** Run `python3 tests/shots_monitor.py /tmp/shots` and check every PNG by eye.
  Things to check:
  - the casing pieces meet with no seams;
  - the labels are readable;
  - the badge is right;
  - the cartridge title fits the label;
  - nothing overlaps.
- [ ] **Step 2:** Run the full suite:
  - `test_nestest`, `test_mappers`, `test_input`, `test_line_cache`
  - `test_snes_audio_unit`, `test_art`, `test_mock_layout`, `test_monitor`, `test_wow`
  - `snestools/batch_png.py` on BANK

  Expected: every one passes.
- [ ] **Step 3:** Bump the version and update the docs. Check `git status` (no game files), then
  commit. Fetch and rebase, push, and confirm the v1.7.0 release and its zip through the REST API.
