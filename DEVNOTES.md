# Forever Arcade: developer notes

This GitHub repository (Roselaine1/ForeverArcade) replaces the old dev kit zip: work in a clone
of it. Everything needed to rebuild and re-test the addon is here. See also `CLAUDE.md`.

## Layout
The addon's files sit at the top of the repo, so a GitHub Desktop clone into
`_forever_\Interface\AddOns\ForeverArcade` is a working install. The dev folders (`tests/`, `tools/`,
`snestools/`, `spike/`, `converter/`) and `DEVNOTES.md`, `README.md`, `CLAUDE.md`, `.github/` sit alongside
them; `.gitattributes` marks those `export-ignore`, so the release zip that
`.github/workflows/release.yml` builds with `git archive` (on every push to main that changes the
addon) holds only what players need. Dev scripts find the addon at the repo root (`tests/luaenv.py`
`ROOT`, `tests/test_wow.py` `ADDON`, `snestools/run_rom.py` `A`). The SNES dev scripts live in
`snestools/` (not `snes/`, which Windows would merge with the addon's `Snes/` folder).
- Addon (repo root, what players install):
  - `ForeverArcade.toc`: `## Version:` is bumped by the release workflow when a version is already out.
  - `Core/Bits.lua`: 8-bit AND/OR/XOR lookup tables (WoW's Lua 5.1 has no fast bit ops).
  - `Core/CPU.lua`: **generated** by `tools/gen_cpu.py`. Edit the generator, not the Lua.
  - `Core/PPU.lua`: scanline PPU (loopy scrolling, sprites, sprite 0, clipping, A12 hook).
    Writes NES colour indices to `ppu.fb[0..61439]` and flags changed 8-pixel strips in `ppu.dirty`.
  - `Core/Mappers.lua`: 62 mappers registered with `def({numbers}, name, setup)`. Slots are offsets into
    flat tables (8 KB PRG, 1 KB CHR). Hooks a mapper may set: `write`, `writeLow` ($4020-$5FFF),
    `readLow`, `write6`/`read6` ($6000-$7FFF), `cpuClock(n)` (cycle IRQs, called per scanline),
    `scanline(y)`/`a12`/`vblank`, `latch(addr)` (MMC2/4), `ppuCtrl(v)`, `bgOff`/`spOff`/`ioOff`
    (separate CHR tables, MMC5), `exAttr`/`exUpper` (MMC5 ext attributes), `chrWrite`.
    Nametables can point anywhere via `H.setNT(slot, table, offset, writable)`.
    `tools/sync_converter.py` copies `FA.MapperNames` into the converter's supported list.
  - `Core/NES.lua`: iNES parsing, CPU bus, controller, frame loop, save states.
  - `UI/Screen.lua`: renderer. Each dirty strip = one solid base texture + one tinted mask per
    extra colour, using `Media/masks.tga` (built by `tools/make_masks.py`) with NEAREST filtering.
  - `Core/APU.lua`: sound channel state (pulse x2, triangle, noise; length/envelope/sweep/linear
    counters, clocked 4x per frame). Passes blargg apu_test 1-2. No DMC, no frame IRQ.
  - `UI/Audio.lua`: per channel, maps note+volume to `Media/Sound/<key>.ogg` and plays it with
    PlaySoundFile("Master"), stopping the previous tone; held notes retrigger at 1.85 s.
  - `Media/Sound/`: 1245 tones from `tools/make_sounds.py` (pulse 3 duties x MIDI 24-108 x 4 levels,
    triangle MIDI 12-108, noise 2 modes x 16 rates x 4 levels; 22 kHz, 2 s, Vorbis) plus the 3 drum
    hits from `tools/make_drums.py`. Committed to the repo; regenerate (from the repo root) with
    `python3 tools/make_sounds.py Media/Sound` and `python3 tools/make_drums.py Media/Sound`.
  - `Snes/CPU65816.lua`: 65816 block recompiler (see below).
  - `Snes/SPC700.lua`: **generated** by `tools/gen_spc700.py` (sound CPU interpreter).
  - `Snes/PPU.lua`: SNES graphics, one scanline at a time. Output `ppu.fb` holds 15-bit BGR colours
    (after colour math and brightness), `ppu.dirty` uses the same strip layout as the NES PPU.
  - `Snes/SNES.lua`: cartridge header detection, memory map (LoROM/HiROM/ExHiROM, lazy ROM pages
    from 4096-byte chunk strings), DMA/HDMA, timers, NMI/IRQ, joypads, SPC700 catch-up and a
    clean-room boot-upload (IPL) handler so no Nintendo boot ROM is needed. Save states, SRAM.
  - `UI/SnesAudio.lua`: SNES sound player (see "SNES sound" below).
  - `UI/Monitor.lua`: the TV. The window (`ForeverArcadeFrame`) is the picture, 256x240 units,
    scaled so one game pixel is n whole physical pixels (biggest that fits, or `db.pixelScale`).
    Draws Rose's Tides Aloft casing (`Media/Monitor/`, layout table `FA.BEZEL`) in design units
    (`bz` = ph/1080*1.1 physical px; shrunk only when the picture is narrower than 660 units),
    power button + CRT effect, status light, volume knob, scanlines, grip, full screen.
  - `UI/Console.lua`: the console under the TV: slot + animated cartridge (cut off at the slot
    line), green display (`setDisplay`/`flash`), RESET/PAUSE/SAVE/LOAD, TURBO, ports, NES/SNES
    badge. Art and layout numbers come from `tools/build_console_art.py`, which writes
    `Media/Console/*.tga` and `UI/ConsoleArt.lua` (edit the script, never those files).
    `UI/Menu.lua`: right-click menu (MenuUtil, or a plain list).
  - `UI/Volume.lua`: WoW has no per-sound volume, so all sound plays on `FA.SOUND_CHANNEL`
    (Ambience) and, while the TV is shown, `Sound_AmbienceVolume`/`Sound_EnableAmbience` follow
    `db.volume`; the user's values are kept in `db.savedCV` and put back on hide, logout and at
    the next login (crash). Same scheme as Tides Aloft.
  - `UI/Main.lua`: wiring, library (scans addons for `## X-FA-Game`, `## X-FA-System`), input,
    saves, minimap, slash. Picking a game: eject old cartridge, make the machine, insert, start it
    under the TV's switch-on effect (`pickSeq` drops callbacks of older picks). Machines share one interface: `frame(render)`, `setButtons(p1, p2)`,
    `reset()`, `getState()/setState()`, `.ppu` (fb, dirty, invalidate), battery RAM. `SYS` holds
    per-system button bits, default keys (`db.binds*` for NES, `db.sbinds*` for SNES) and pad maps.
  - `ForeverArcade ROM Converter.html`: offline converter. The `// BEGIN CORE ... // END CORE`
    section is pure JS reused by the tests. `converter/vorbis.js` (OGG Vorbis encoder) and
    `converter/snessound.js` (SavedVariables reader, S-DSP note renderer, pack builder) are the
    sources of the VORBIS / SNES SOUND blocks: edit those, then run `python3 tools/sync_converter.py`.
  - `ForeverArcade Transfer.bat`: export/import addon, games, sound packs and SavedVariables between
    PCs. Plain CMD only (no PowerShell, nothing downloaded or scheduled); CRLF line endings
    (`.gitattributes`). Export makes `ForeverArcade_Transfer` on the Desktop (read from the registry's
    User Shell Folders, so a OneDrive Desktop works), never inside the addon or the git clone, skips
    `ForeverArcade_Transfer` and `.git` folders, and puts a copy of the .bat inside. Import looks
    next to the .bat, then in the .bat's own folder, then on the Desktop; its addon copy runs in one
    parenthesised block so overwriting the running .bat is harmless.
  - `README.txt` (player readme) and `LICENSE` ship in the release zip too.
- Dev folders (not in the release zip): `tests/`, `tools/`, `snestools/` (SNES test scripts), `spike/`
  (early speed experiments), `converter/` (sources inlined into the converter page).
- Data addon format: `ForeverArcade_<Slug>/` with a LoadOnDemand TOC (`X-FA-Game`, `X-FA-Id` =
  CRC32 of the file, `X-FA-System` = NES or SNES; missing means NES) and `rom.lua` setting
  `ForeverArcade_ROMS[id] = {title, system, size, chunks = {...}}` (4096-byte string chunks; SNES
  data has any 512-byte copier header removed). `tools/sync_converter.py` also copies
  `FA.SnesUnsupportedChips` into the converter. These folders (and `<game>_Sound/` packs) are made
  on the player's PC and are in `.gitignore`: never commit them.

## Target client
WoW: Forever, `## Interface: 16001, 16002`, modern mainline UI API (C_AddOns, SetTexture with
filter mode, SetPropagateKeyboardInput is blocked in combat, so input is released on
PLAYER_REGEN_DISABLED).

## Tests (Linux/macOS, Python 3)
    pip install lupa cynes numpy pillow
    git clone --depth 1 https://github.com/christopherpow/nes-test-roms.git ../nes-test-roms   # next to the repo
    python3 tests/test_nestest.py      # CPU vs nestest.log, all 8991 lines
    python3 tests/blargg.py ../nes-test-roms/instr_test-v5/official_only.nes
    python3 tests/batch.py             # pixel comparison vs the cynes reference emulator
    node tests/convert_node.js /tmp/g.zip <game>[::Title][::cover.tga] ... && (unzip to /tmp/fa_addons)
                                       # letter packs; --single first makes old one-folder-per-game addons
    sh tests/make_wow_pack.sh                  # the test games, from the public ROMs next to the repo
    python3 tests/test_wow.py /tmp/fa_addons   # mocked WoW client end to end (NES + SNES)
    node tests/test_packs_node.js; node tests/test_covers_node.js   # converter CORE: packs, covers, libretro
    python3 tests/test_packs_wow.py; python3 tests/test_shelf.py     # addon: reading packs, the cover shelf
    python3 tests/test_converter_page.py [<ForeverArcade.lua>]       # the page: folder, covers, Update my games
    python3 tests/shots_shelf.py /tmp/shelf.png                      # the shelf, to check by eye
    python3 tests/test_install_bat.py                                # Install games.bat, static checks
SNES (public test material only):
    git clone --depth 1 https://github.com/PeterLemon/SNES.git ../snes-tests  # krom's test ROMs + reference PNGs
    python3 tests/test_mock_layout.py; python3 tests/test_art.py   # mock layout, console art
    python3 tests/test_monitor.py                         # TV + console (needs /tmp/fa_addons)
    python3 tests/shots_monitor.py /tmp/shots /tmp/fa_shots_addons   # screenshots to check by eye
    python3 snestools/batch_png.py ../snes-tests/PPU 150        # pixel match vs reference screenshots
    python3 snestools/batch_png.py ../snes-tests/CPUTest/CPU 150
    python3 snestools/final_frame.py 2500 ../snes-tests/CPUTest/SPC700/*/*.sfc   # SPC700 tests run to the end
    python3 snestools/best_frame.py 700 <animated test.sfc>   # best frame for animated demos
    python3 snestools/input_scan.py <test.sfc> R 140          # hold a button (controller-driven demos)
    python3 snestools/test_sst.py; python3 snestools/test_spc.py  # SingleStepTests 65816 / SPC700 (fetch_sst.sh)
    python3 snestools/notes.py <game.sfc> 10                 # sound-chip note events
    python3 tests/test_snes_sound.py /tmp/fa_snd_games Twinkle 40 /tmp/mix.wav   # converted SPC700 demos
    python3 snestools/spc_dump.py <game.sfc> /tmp/x.spc && ffmpeg -f libgme -sample_rate 32000 -i /tmp/x.spc -t 40 -ac 1 /tmp/ref.wav
    python3 tests/cmp_audio.py /tmp/mix.wav /tmp/ref.wav
    python3 tests/test_snes_audio_unit.py
    cd snes && python3 run_diff.py 200                 # recompiler vs single-step, random programs
Run these from the repo root. Set `NES_TEST_ROMS` if the test ROMs live elsewhere. Only use public
test ROMs/homebrew in tests, keep them outside the repo, and never commit ROMs, reference PNGs or
converted game folders.

## NES speed (1.6.0)
Measured in plain Lua 5.1 on public homebrew (tests/nes_profile.py), per emulated frame:
- Graphics was the big cost (about 10 ms of 14). Now:
  - Line cache: a line whose inputs match last frame's (v and fine x at the line start, control and
    mask bits, per-row versions of the nametable rows and attribute bytes it reads, palette / CHR-RAM /
    mapping versions, the 8 CHR bank offsets, and the exact sprites on it with per-sprite versions) is
    not redrawn; its sprite-0 hit is replayed. Off for mappers with PPU hooks (MMC2/4/5 latch,
    separate BG/sprite CHR, ExRAM attributes) and for nametables outside CIRAM.
    `tests/test_line_cache.py` runs ~80 ROMs with the cache on and off (and frame skips) and
    requires identical pictures and CPU state.
  - Decoded tile rows (`ROWS[chrIndex * 8 + palette]`), unchecked 8-pixel copies for fully visible
    tiles, sprite compose only over pixels sprites touched, 8-pixel commit compares.
  - Sprites bucketed by line when OAM changes (OAM DMA only bumps versions for bytes that differ).
  - Frame skip (`frame(false)`) skips pixel work except lines with sprite 0 on them.
  - Result: static screens 14 ms -> 4-5 ms; scrolling games 15 ms -> 10 ms. The CPU (about 3.5 ms)
    is now the larger part for static screens.
- WoW side: both PPUs flag changed rows (`ppu.dirtyRow`), so `Screen.draw` looks at those rows only
  instead of all 7680 strips every frame.

## NES status (1.3.0, unchanged in 1.4.0)
- CPU: nestest 100%, blargg instr_test-v5 official_only: all 16 pass. instr_misc dummy reads: fails.
- PPU: pixel-identical to the reference on nestest, scrolltest, spritecans, sprite hit tests,
  240p test suite, oam3, high-hopes, palette/vram tests. Mid-scanline raster effects differ.
- MMC3: tests 1, 2, 3, 5 pass; 4 (exact IRQ scanline timing) fails.
- Mappers: `tests/test_mappers.py` runs 520 register-level checks over every mapper using synthetic
  cartridges whose banks are labelled with their own numbers. Public MMC5 ExRAM, mapper 22 and BNROM
  test ROMs render correctly (`tests/render.py`). No reference emulator for these here: cycle-IRQ
  mappers are emulated with per-scanline granularity, so raster splits may be off by a line.
- Speed in reference Lua 5.1: roughly 50-80 emulated fps on a desktop CPU before WoW draw cost.

## Input (1.3.0)
- Player 2 pad on $4017 (`nes.setButtons(p1, p2)`), keyboard binds `db.binds2`, arrows move to P2 when 2P is on.
- Zapper on port 2 (`nes.zapper`): light = bright pixel (3x3) at the cursor while the current scanline is within
  26 lines after the cursor row; trigger from mouse down on the screen. Per-game toggle `db.zapper[id]`.
- Gamepad: `OnGamePadButtonDown/Up` (PAD1/PAD3 = B, PAD2/PAD4 = A, PADFORWARD = Start, PADBACK = Select) while the
  screen has focus; left stick polled via `C_GamePad.GetDeviceMappedState()`. Needs CVar GamePadEnable = 1.
- DMC: `apu.takeDrum()` reports sample starts; `FA.DrumKey(rate, lenReg)` picks d_kick/d_snare/d_hat
  (`tools/make_drums.py`). Exact DPCM playback would need per-game sample rendering in the converter.

## SNES status (graphics/CPU at 1.4.0, sound added in 1.5.0)
- 65816: SingleStepTests 65816, 300 tests per opcode file (every opcode, native + emulation):
  all pass on registers, memory and cycle counts. Recompiler differential test: 0 differences.
- SPC700: SingleStepTests SPC700, 38,400 tests: all pass including cycles. krom's SPC700 test ROMs
  (ADC/AND/DEC/EOR/INC/ORA/SBC) run to their final PASS page, identical to the reference.
- CPU test ROMs (krom CPUTest/CPU): all match the reference screenshots.
- PPU (krom PPU tests): pixel-identical on BG map tests (2/4/8 bpp, flips, all sizes), high-colour
  blends, per-tile-row HDMA palettes, Mode 7 (HDMA, perspective, StarWars demo at frame 264),
  window HDMA, red-space HDMA variants, interlace RPG/Myst/Simpsons, mosaic modes 3 and 5 (with R
  held), wave HDMA (frame 185), BANK tests (LoROM/HiROM, Slow/FastROM, WRAM).
  Remaining differences, all explained:
  - Controller-driven demos (RotZoom, WindowMultiHDMA, InterlaceScroll, mosaic at start): the
    references were captured after button presses.
  - HiColor1241DLair and InterlaceFont: the reference PNGs are offset by 1 and 5 lines; shifted,
    they match 100% / 99.4%.
  - Pseudo-hi-res with colour math (3.4% of pixels): the reference applies colour math to the
    even (sub screen) pixel as well; we blend the raw sub pixel.
- Not emulated: coprocessor chips (rejected with a message), offset-per-tile (modes 2/4/6), the
  34-tile-per-line sprite limit, sound output (SPC700 + DSP registers run so games don't hang).
- Fixes this round: BGnHOFS write-twice kept only 10 bits, losing the low 3 bits of the first
  write (any H-scroll with bit 2 set in the low byte was off by 4); hi-res BG h-scroll is doubled;
  hi-res mosaic counts 512-dot pixels; interlace modes 5/6 fetch 448-line planes (field 0 shown);
  OBJ interlace halves sprite height; $213F reports PAL consoles; PAL games paced at 50 Hz.

## SNES sound
WoW plays only pre-existing .ogg/.mp3 files (PlaySoundFile, StopSound(handle, fadeMs)), so:
- `Snes/SNES.lua` doesn't mix audio. DSP writes produce events in `snes.snd` (k=1 key-on with a
  voice snapshot and sample identity, 2 key-off, 3 ADSR/GAIN write, 4 FLG). Sample identity:
  walk BRR blocks from the directory entry to END (+ loop data), two polynomial hashes; cached per
  (start, loop) and invalidated by per-page ARAM write versions. Cache capped at 512 entries.
- `UI/SnesAudio.lua` learns into `ForeverArcadeDB.snesNotes[gameId]` = { title, addon,
  samples[id] = {h = BRR hex, l = loop block or -1, x = separate loop hex}, echo[id] = {d EDL,
  f EFB, v EVOL, m MVOL, c FIR hex}, notes[key] = longest hold (cs) }, and plays sound packs.
  Keys: `<sample id|n<clk>>_<aXXXX|gXX>_<pitch hex>_<level>[_e<echo id>]` + `_c` (continuation:
  looped part, 2 s, for long holds / pitch slides (whole semitones from the key-on pitch) /
  volume or envelope changes / noise-rate changes) or `_t<r|x|gXX><hold/20ms>` (tail: what
  follows a key-off release, a cut by a new key-on, or a gain fade, incl. echo). Level = 3 dB
  steps of max(VOL)*MVOL. Envelope writes only count if no key-on follows in the same frame
  (drivers set up the next instrument first). Caps: 3 MB of sample hex, 20000 notes per game.
- Echo is linear, so each note's echo is rendered with the note; tails carry it past the note's
  end. Tails within 40 ms of hold time share one file (`alias` in the pack manifest).
- Converter renders at 32 kHz: BRR decode as the DSP does it (filters, clamp, wrap), 4-tap
  Gaussian-shaped interpolation (computed kernel, sigma 0.63 samples; no console ROM data),
  ADSR/GAIN with the 32-entry rate table, release -8/sample, noise LFSR, echo (delay line, 8-tap
  FIR, feedback, EVOL), 3 dB headroom. Encodes with `FAVorbis` (Q 20, 14 for tails/continuations).
- Pack addon: `<game addon>_Sound/` with LoadOnDemand TOC (`X-FA-Sound: <game id>`), `sound.lua`
  (`ForeverArcade_SOUNDS[id] = {dir, files = {key = cs}, alias = {key = key}}`), `s/<key>.ogg`.
- FAVorbis (converter/vorbis.js): mono, blocksize 256 only, floor 1 (16 log-spaced posts, coded
  coarse-to-fine, Huffman), residue 1 with classes silent / small (pairs book, -2..2) / large
  (scalar Huffman, -31..31); Q = largest residue per band, reduced for flat (noisy) spectra; MDCT
  scale 4/N. Verified with libvorbis (libsndfile and ffmpeg) and ffmpeg's own decoder: exact
  length, unity gain, 30-35 dB SNR on tones.
- Verification: `tests/test_snes_sound.py` (learn -> SavedVariables -> node pack build -> play
  with the pack in the mocked client -> mixdown WAV), `snestools/spc_dump.py` (sound CPU state as a
  standard .spc after the game uploads its driver) rendered by libgme at 32 kHz
  (`ffmpeg -f libgme -sample_rate 32000`; the default 44.1 kHz path speeds songs up ~0.25%), then
  `tests/cmp_audio.py`. krom's Twinkle / ItaloTest: every note onset within 30 ms of the reference
  (frame granularity), identical tempo, spectral similarity 0.96-0.97, level about 3 dB under
  libgme (gme applies gain 1.4, plus our headroom). PlayNoise: same envelopes; differs where the
  console's free-running noise generator gives each hit a different noise pattern.
  `tests/test_snes_audio_unit.py` covers vibrato, slides, fades, long holds, tails, set-up writes.
  `tests/test_converter_page.py` drives the page in headless Chromium (Playwright).
- Not done: stereo panning (mono files), pitch modulation (PMON), echo state carried across
  continuations, per-note noise LFSR phase.

## SNES speed techniques
- 65816 block recompiler: runs of up to 48 instructions become Lua functions (loadstring), keyed by
  (PB:PC, E, M, X, D); registers travel as arguments/returns; flags tracked statically through
  REP/SEP; self-modifying-code guard for RAM blocks and per-256-byte-page invalidation.
- SPC700 catch-up scheduling: the sound CPU only runs when the main CPU touches its ports and at
  the end of each frame.
- Lazy ROM pages: the ROM stays as 4096-byte strings; a page is turned into a byte table on first use.
- PPU: decoded tile-row cache (invalidated per VRAM byte); per-line change signatures (weighted
  register hash + memory version) skip lines identical to last frame; sprites bucketed by line
  when OAM changes; sprite merge limited to the span sprites touched; table-decoded tilemap
  attributes and an unchecked inner loop for fully visible tiles; Mode 7 stepped incrementally
  with no function calls per pixel; final colour pass has a direct path (no colour math, full
  brightness) and table-driven add/subtract/halve and brightness otherwise; hi-res output blends
  the two half-pixels (sub, main) like a TV.
- Measured in plain Lua 5.1 (desktop CPU), emulation + graphics, render every frame:
  wave HDMA (every line scrolled) 75 fps, Mode 7 scroller with colour math 36 fps, static or
  mostly static screens 150-230 fps. Emulation alone 150-230 fps on the test ROMs.
- WoW draw cost dominates on full-screen photographic motion (~50k texture updates per frame in
  the worst case, half in Fast mode). Ordinary tile art changes far fewer strips. Main.lua runs up
  to 2 machine frames per update and draws only the last (automatic frame skip), and shows
  "% speed" under the buttons.

## Speed round 2 (1.9.0) and the checklist for a new system
Every speed-up below gives the same results as before. Each has an off switch, and a lockstep
test runs the machine twice (speed-ups off and on) over public ROMs, comparing state and pictures
after every frame. Measured in desktop Lua 5.1:
- **NES CPU block recompiler** (`tools/gen_cpu.py` -> `Core/CPU.lua`):
  - **Blocks:** ROM code from $8000-$FFFF becomes Lua functions, keyed by PC plus the physical
    PRG offset, so bank switches pick other blocks. Blocks never cross an 8 KB slot.
  - **What a block does:** constant operands; zero page, stack and constant RAM addresses become
    `ram[]` accesses. Blocks check the budget after every instruction, exactly where the
    interpreter would stop. They end after any store that might reach I/O or a mapper, and they
    leave PHP/PLP/CLI/SEI/RTI/BRK to the interpreter.
  - **Code in RAM** is always interpreted.
  - **Switches and test:** `cpu.jit`, `cpu.idle`; `tests/test_cpu_jit.py` (93 ROMs).
  - **Result:** NES CPU 3-4 ms -> 0.7-1.6 ms per frame.
- **Idle-loop skipping** (NES, SNES main CPU, SNES sound CPU):
  - **The rule:** take a loop that comes back to its start with every register equal to the last
    time, with no writes and no "volatile" reads in between. Nothing can change it until the next
    event, because interrupts and I/O state only change between `run()` calls. So whole
    iterations are skipped by adding their cycles.
  - **What the bus counts:** writes, plus volatile reads, which return time-dependent values or
    change state on read:
    - NES: $2007, $4016/7, mapper read hooks;
    - SNES: $2137-$21FF, $4016/7, $4212.
  - **The sound CPU** may skip up to the next timer tick (`nextTimerTick`). Its clock is kept in
    whole cycles (`spcCatchUp` floors its target), so the timer arithmetic stays exact.
  - **Switches and test:** `cpu.idle`, `spc.idle`; `tests/test_snes_idle.py` (42 ROMs).
  - **Result:** a music demo went from 5.9 to 1.4 ms per frame.
- **NES scrolling:**
  - each nametable tile row is decoded once per fine-y into a 256-pixel row, keyed by the row's
    versions, CHR version and banks, and also kept in final colours;
  - scrolled lines copy from the one or two rows they span, and sprite-free lines are committed
    straight from the colour rows.
  - Switch `ppu.noRowBuf`; `tests/test_line_cache.py`.
  - **A bug the test caught:** a row's colour copy must be tied to that row's build (`gen`).
    Otherwise a mid-frame CHR bank switch shows stale colours.
- **SNES per-line invalidation:**
  - **Signature:** a line's signature is `regHash` plus a positive weighted sum of the versions it
    reads:
    - CGRAM;
    - per shown background, the tilemap row's 1 KB VRAM blocks (the whole map for hi-res or
      mosaic) and its character 8 KB chunks;
    - sprite character chunks.
  - **Sprites:** the exact sprite list on the line, with per-sprite OAM versions.
  - **Why it's sound:** versions only go up, so the sum changes whenever anything the line shows
    does.
  - **Result:** a moving sprite redraws only its lines, not all 224 (`tests/test_snes_linecache.py`).
  - **Also:** a per-tile hi-res background path (modes 5/6 without mosaic: 70 -> 35 ms per frame
    in a mode 5 game), and a no-rotation mode 7 path. Switches `ppu.noCache`, `ppu.slowHires`,
    `ppu.slowM7`.
- **Checklist for a new system (Game Boy etc.):**
  1. Write the interpreter first, with a cycle budget per `run()`.
  2. Keep interrupts and I/O changes between `run()` calls.
  3. Add idle-loop skipping with bus counters for writes and volatile reads; for timers, skip only
     up to the next tick.
  4. Add a block recompiler for ROM code: blocks keyed by the physical bank offset, ending after
     I/O stores and checking the budget per instruction.
  5. On the picture side:
     - a per-line signature built from monotonic versions;
     - decoded tile rows;
     - scrolled lines copied from row buffers;
     - only changed 8-pixel strips marked dirty (`UI/Screen.lua` draws only those).
  6. Give each technique an off switch and a lockstep equivalence test from the start.

## Game library: letter packs, covers, shelf (1.10.0)
- The converter writes one LoadOnDemand addon per first letter and system: `ForeverArcade_Games_<L>`,
  `ForeverArcade_SNES_<L>` (`L` = A-Z or `0`). The TOC lists its games (`X-FA-Pack: 1`, `X-FA-Count`,
  `X-FA-G<k>: id|system|cover 0/1|title`) and one `<id>.lua` per game in the old `ForeverArcade_ROMS[id]`
  format; covers are `Covers/<id>.tga` (256x256, 24-bit, top-left origin, picture in the top-left 192x256).
  Ids are still the CRC32 of the game data, so saves carry over. Old single-game folders still load; one
  whose id is also in a pack is listed as old on the shelf.
- `scanGames` (UI/Main.lua) reads only TOC metadata; covers are drawn from their files without loading
  the pack. `UI/Shelf.lua` builds only the tiles that fit and reuses them when scrolling.
- Covers: the page matches pictures to game files by name (libretro's `&*/:`<>?\|"` -> `_` rule),
  then by title without tags. "Find covers online" names each game by its CRC in libretro-database's
  No-Intro list (NES: with or without the 16-byte header), downloads
  `libretro-thumbnails/<system repo>/master/Named_Boxarts/<name>.png` from raw.githubusercontent.com
  (CORS `*`), and falls back to the repo's name list (GitHub API, one request) by title.
- "Update my games" uses the File System Access API (Edge/Chrome; works on a `file://` page) to read
  the games folder (handle kept in IndexedDB) and save downloaded covers there. It can't write AddOns:
  browsers refuse folders under Program Files ("contains system files"). So it downloads the zip and
  `Install games.bat` (plain CMD, CRLF, run by double-click only) checks with `tar -tf` that the zip
  holds only letter folders, removes `ForeverArcade_Games_?` / `ForeverArcade_SNES_?` and `tar -xf`s it.
  `tests/test_install_bat.py` checks it statically; it can only really run on Windows.
- Still to confirm in the real client: a cover shows before its pack is loaded, and a pack TOC with
  60+ `X-FA-G` lines is read in full.

## Ideas / next steps
- SNES sound: stereo files (pan buckets), PMON. Graphics: offset-per-tile, SA-1/Super FX/DSP-1.
- MMC5 vertical split, FDS (needs the user's own BIOS), rewind.
- Other systems (Game Boy etc.) as extra cores in the same addon.

## Code checks

Every push runs `.github/workflows/checks.yml`: `python3 tests/checks/lua51_check.py .` (nothing newer than the game's Lua 5.1), `luacheck .` (unused variables and functions; settings in `.luacheckrc`), `python3 tests/checks/dead_exports.py . tests snestools tools` (functions shared between files that nothing calls), then the tests above, the end-to-end one included (it clones the public test ROMs). The check scripts are copies: the one copy lives in StealthCombatUI's `shared/` folder, and `shared/sync.py` updates them here.
