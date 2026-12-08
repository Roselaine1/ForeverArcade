FOREVER ARCADE 1.10.1 - an NES and SNES emulator for WoW: Forever
by Rose Laine

INSTALL
1. Copy the "ForeverArcade" folder into your Forever addons folder, usually:
   C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns
2. Keep your games (.nes, .sfc, .smc) in one folder on your PC. Subfolders are fine.
3. Open "ForeverArcade ROM Converter.html" inside the ForeverArcade folder (double-click;
   it opens in your browser). In Edge or Chrome, click "Update my games":
   - the first time, choose your games folder (the page remembers it);
   - the page reads every game, finds missing cover art online (libretro's box-art
     collection on GitHub; untick "Find missing covers online" to skip that) and downloads
     "ForeverArcade Games.zip": one folder per letter (ForeverArcade_Games_M, SNES games in
     ForeverArcade_SNES_M). Downloaded covers are also saved in a "Forever Arcade covers"
     folder inside your games folder, so next time they're found without downloading.
   Then double-click "Install games.bat" in your AddOns\ForeverArcade folder. It puts the
   newest "ForeverArcade Games.zip" from your Downloads into AddOns, replacing only the
   letter folders. (Browsers aren't allowed to write into Program Files themselves.)
   You can also drag a zip onto Install games.bat, or unzip it into AddOns by hand.
   In other browsers: choose your games folder, click "Download addon zip", then the same.
4. Restart WoW (new addons need a full restart, not /reload).
5. Type /arcade or click the gear button on the minimap, then pick a game: click the
   cartridge slot on top of the console.

YOUR GAMES SHELF
Your games show as covers on the TV. Type in the search box to find one, or click a
letter in the A-Z strip to jump there (# is for titles starting with a number). Games
without a cover show a cartridge with their name. Your own pictures win over downloaded
ones: put "Game Name (USA).png" (or .jpg) next to "Game Name (USA).nes", or click a
cover on the converter page to choose a picture. Titles like "Legend of Zelda, The" are
shown as "The Legend of Zelda" and sorted under L. Picking a game loads only that
letter's folder, so big libraries stay light.
Upgrading from 1.9 or older: the old one-folder-per-game folders (like
ForeverArcade_MetalGear) still work. Once your games are in letter folders, the shelf
tells you which old folders can be deleted.

PLAYING
Click the game screen to give it the keyboard. While it has the keyboard, no key reaches
WoW (no accidental mounts or spells). Esc gives the keyboard back to WoW. Entering combat
also gives it back automatically.
  D-pad    Arrow keys or W A S D
  A        X, K or Space
  B        Z or J
  Start    Enter
  Select   Right Shift or Backspace
Controller: type /arcade gamepad once (turns on WoW's controller support), click the
game screen, then use the d-pad or left stick, B/A, Start (Menu) and Select (Back).
Two players: click controller port 2 on the console. Player 2 uses the arrow keys plus numpad 1 (B), 2 (A), 3 (Start)
and 0 (Select); player 1 keeps W A S D. Change with /arcade bind2 <BUTTON> <KEY>.
Light gun (Duck Hunt, Hogan's Alley...): click port 2 again to plug in the light gun, aim
with the mouse over the screen and click to shoot. It's remembered per game.
Change a control:  /arcade bind A L     (makes L the A button)
Show controls:     /arcade binds        Reset: /arcade resetbinds

SNES CONTROLS
  D-pad    Arrow keys or W A S D
  B / A    Z or J  /  X or K
  Y / X    C or U  /  V or I
  L / R    Q  /  E
  Start    Enter          Select   Right Shift or Backspace
Controller (Xbox-style labels): A is SNES B, B is SNES A, X is SNES Y, Y is SNES X, so the
buttons sit where they do on a SNES pad. Shoulders and triggers = L/R, Menu = Start,
Back = Select.
Two players: player 2 uses the arrow keys plus numpad 1 (B), 2 (A), 4 (Y), 5 (X),
7 (L), 9 (R), 3 (Start) and 0 (Select).
NES and SNES keep separate controls. /arcade bind and /arcade binds work on the system
of the game that's running.

THE TV AND CONSOLE
The game plays on a little TV standing on a console:
  Cartridge slot   click it (or the cartridge) to pick a game; the cartridge slides in
  RESET            console reset
  PAUSE            pause / resume
  SAVE / LOAD      one save state per game, kept between sessions (F5 / F9 while playing)
  TURBO            draws every other line; use it if a game runs slowly
  Ports 1 and 2    click port 2 for a second controller, again for the light gun (NES)
  Green display    what's happening and the speed (100% = full speed)
  NES / SNES       the system of the game that's in
  Power button     switches the TV off (the game pauses and keeps its save)
  Volume knob      scroll or drag up/down to turn it, click to mute
                   (also /arcade volume 0-100 and /arcade sound)
  Corner grip      drag to resize; the picture always stays sharp. Double-click: biggest
F11 (or /arcade full) switches full screen on and off. Right-click the TV or console for
the menu: casing colour (beige, charcoal, black or off), scanlines, effects, picture size,
two players, light gun, drums and controls. Drag the casing to move the TV.
Battery saves (games that save on the cartridge) are kept automatically.

VOLUME
WoW can't set the volume of single sounds, so Forever Arcade plays on WoW's Ambience
channel and, while the TV is open, sets that channel to the knob. Your own Ambience
setting comes back when you close the TV (and at logout, or the next login if WoW
crashed). While the TV is open, WoW's ambient sounds (wind, rain) follow the knob too.

SNES SOUND (SOUND PACKS)
WoW can only play sound files that were already there when it started, so SNES music
is made in two steps. Each game gets its own sound pack:
1. Play the game with Forever Arcade. Every note the console's sound chip plays (the
   game's own instrument samples, pitch, volume, echo, note length) is learned as you
   go. A song is learned once you've heard it.
2. Type /reload (or log out) so WoW saves what was learned. Open "ForeverArcade ROM
   Converter.html", and under "Sound packs" choose ForeverArcade.lua from
   World of Warcraft\_forever_\WTF\Account\<your account>\SavedVariables.
   Click "Make sound packs" and unzip the download into your AddOns folder.
3. Restart WoW. The game now plays its music and sound effects.
Notes the pack doesn't have yet are silent and keep being learned; rebuild the pack
whenever you like (unzipping over the old one replaces it). /arcade soundpack shows
how many learned notes the pack covers; /arcade forgetsound clears a game's notes.

MOVING TO ANOTHER PC
Close WoW, run "ForeverArcade Transfer.bat" (in your AddOns\ForeverArcade folder) and
choose 1 (Export). It makes a ForeverArcade_Transfer folder on your Desktop, with a copy
of the .bat inside. Copy that folder to the other PC (USB stick, OneDrive, anything),
run the .bat inside it there and choose 2 (Import). It copies the addon, your converted
games, sound packs and saves. The .bat is plain Windows commands: open it in Notepad to
see everything it does.

SUPPORTED NES CARTRIDGES (62 mapper types)
Nintendo: NROM, MMC1, UxROM, CNROM, MMC2, MMC3, MMC4, MMC5, AxROM, BNROM, CPROM, TxSROM, TQROM
Konami: VRC1, VRC2, VRC3, VRC4, VRC6, VRC7      Namco: 108/109/118/129/3425, 163, 175/340
Sunsoft: 1, 2, 3, 4, FME-7/5B                   Bandai FCG, Jaleco SS88006, JF-11/14, mapper 87
Irem G-101, H3001, TAM-S1, 78                   Taito TC0190, TC0690, X1-005, X1-017
Tengen RAMBO-1, Color Dreams, GxROM, Camerica, AVE NINA, and a few more.
That covers nearly all US releases and most Japanese Famicom cartridges. The converter
tells you if a file uses something else.

SUPPORTED SNES CARTRIDGES
LoROM, HiROM and ExHiROM games, with or without battery saves, 60 Hz and 50 Hz (PAL).
All graphics modes 0-7 including Mode 7, hi-res (512 wide is blended to 256), interlace,
mosaic, windows, colour math and HDMA effects. Copier headers (.smc) are removed for you.
Not yet: cartridges with an extra chip (Super FX, SA-1, DSP-1, S-DD1, CX4, SPC7110 and
others). The converter tells you when a game needs one.

KNOWN LIMITS
- Sound is rebuilt from pre-recorded tones because WoW can't generate audio: melodies,
  bass and noise drums play. Sampled sounds (DPCM) are replaced by generic kick, snare
  and hat hits (/arcade drums turns them off), sampled voices are silent, the extra sound
  chips in some Japanese cartridges are silent, and fast effects can sound a little stepped.
  Volume follows your WoW master volume.
- SNES sound needs a sound pack (see above). Music plays in mono (no left/right
  panning), echo and reverb are included, volume is in 3 dB steps, the noise generator
  restarts with each note, and pitch-modulation effects play without the modulation.
  Very long notes, slides and fades switch between pre-made pieces, which can be heard
  as a small step now and then.
- SNES speed depends on the game and your PC. Busy full-screen effects (rotating Mode 7
  floors, wavy photos) cost the most and may drop below full speed. Press Fast if so.
- Famicom Disk System games (.fds) aren't supported.
- Speed depends on your PC. If a game runs slowly, press Fast.
- A few rare hardware tricks (exact MMC3 IRQ timing, CPU dummy reads, mid-scanline
  palette effects) aren't emulated, so a handful of games may show glitches.

The ForeverArcade folder contains no game data. Your converted game addons do, so
keep those to yourself.
