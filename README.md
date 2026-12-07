# Forever Arcade

Built for **World of Warcraft: Forever** (interface 16001 / 16002).

An **NES and SNES emulator** in a window inside WoW. Play your own cartridges' game files during flights, queues and breaks: type `/arcade` or click the gear button on the minimap, pick a game, and play.

**The addon contains no games.** You convert game files you own with the converter page that comes with it. The converted games and SNES sound packs are made on your PC and stay there: don't upload or share them.

## Install (one time)

1. **Install the addon with GitHub Desktop.** Launch Forever once first so `_forever_\Interface\AddOns` exists. In GitHub Desktop: **File > Clone repository**, pick `Roselaine1/ForeverArcade`, and set **Local path** to
   `World of Warcraft\_forever_\Interface\AddOns\ForeverArcade` (exactly that name).
   This is the Forever folder, not `_classic_era_` or `_retail_`. The usual full path is
   `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverArcade`.
   (Without GitHub Desktop: download `ForeverArcade-v….zip` from the [latest release](https://github.com/Roselaine1/ForeverArcade/releases/latest) and unzip it into that `AddOns` folder, so you get `AddOns\ForeverArcade\ForeverArcade.toc`.)

2. **Convert your games.** Open the `ForeverArcade` addon folder and double-click **`ForeverArcade ROM Converter.html`**. It runs in your browser, offline; nothing is uploaded. Choose your `.nes`, `.sfc` or `.smc` files and click **Download addon zip**.

3. **Unzip that download into the same `AddOns` folder.** Each game becomes its own `ForeverArcade_<Name>` folder next to `ForeverArcade`.

4. **Restart WoW** (new addons need a full restart, not `/reload`).

5. Type `/arcade` or click the gear button on the minimap, then pick a game.

## Updating

Open GitHub Desktop, pick ForeverArcade, click **Fetch origin**, then **Pull origin**, then restart WoW. (`/reload` is enough for most updates, but WoW only finds new files, such as new sounds, when it starts.) Your converted games and sound packs are separate `ForeverArcade_…` folders, so a pull never touches them.

Without GitHub Desktop: unzip the new release over your `ForeverArcade` folder and let it replace files.

## SNES sound (sound packs)

WoW can only play sound files that were already there when it started, so SNES music is made in two steps. Each game gets its own sound pack:

1. **Play the game with Forever Arcade.** Every note the console's sound chip plays (the game's own instrument samples, pitch, volume, echo, note length) is learned as you go. A song is learned once you've heard it.
2. **Build the pack.** Type `/reload` (or log out) so WoW saves what was learned. Open `ForeverArcade ROM Converter.html`, and under **Sound packs** choose `ForeverArcade.lua` from
   `World of Warcraft\_forever_\WTF\Account\<your account>\SavedVariables`.
   Click **Make sound packs** and unzip the download into your `AddOns` folder.
3. **Restart WoW.** The game now plays its music and sound effects.

Notes the pack doesn't have yet are silent and keep being learned; rebuild the pack whenever you like (unzipping over the old one replaces it). `/arcade soundpack` shows how many learned notes the pack covers; `/arcade forgetsound` clears a game's notes.

Sound packs are made from your games' own instrument samples, so keep them with your games: don't upload or share them either.

## Controls

Click the game screen to give it the keyboard. **Esc** gives the keyboard back to WoW. Entering combat also gives it back automatically.

| | NES | SNES |
|---|---|---|
| D-pad | Arrow keys or W A S D | Arrow keys or W A S D |
| A | X, K or Space | X or K |
| B | Z or J | Z or J |
| Y / X | | C or U / V or I |
| L / R | | Q / E |
| Start | Enter | Enter |
| Select | Right Shift or Backspace | Right Shift or Backspace |

- **Controller:** type `/arcade gamepad` once (turns on WoW's controller support), click the game screen, then use the d-pad or left stick, B/A, Start (Menu) and Select (Back). For SNES games (Xbox-style labels): A is SNES B, B is SNES A, X is SNES Y, Y is SNES X, so the buttons sit where they do on a SNES pad. Shoulders and triggers = L/R.
- **Two players:** click controller port 2 on the console. Player 2 uses the arrow keys plus numpad 1 (B), 2 (A), 3 (Start) and 0 (Select); on SNES also numpad 4 (Y), 5 (X), 7 (L) and 9 (R). Player 1 keeps W A S D. Change with `/arcade bind2 <BUTTON> <KEY>`.
- **Light gun** (Duck Hunt, Hogan's Alley...): click port 2 again to plug in the light gun, aim with the mouse over the screen and click to shoot. It's remembered per game.
- **Change a control:** `/arcade bind A L` (makes L the A button). Show controls: `/arcade binds`. Reset: `/arcade resetbinds`. NES and SNES keep separate controls; these commands work on the system of the game that's running.

The game plays on a little TV (the Tides Aloft monitor) standing on a console. Click the **cartridge slot** to pick a game and watch the cartridge go in. The console has **RESET**, **PAUSE**, **SAVE / LOAD** (one save state per game, kept between sessions; F5 / F9 while playing), a **TURBO** switch (draws every other line; use it if a game runs slowly), **controller ports** (click port 2 for a second controller, again for the light gun), a green **display** with what's happening and the speed, and an **NES / SNES** badge. The TV has a **power** button, a **volume** knob (scroll or drag to turn, click to mute; `/arcade volume 0-100`) and a corner **grip** to resize (the picture always stays sharp); F11 is full screen. Right-click for casing colour (beige, charcoal, black or off), scanlines, effects and picture size. Battery saves are kept automatically.

Type `/arcade help` for the full list of commands.

## Moving to another PC

Close WoW, run **`ForeverArcade Transfer.bat`** (in your `AddOns\ForeverArcade` folder) and choose **1 (Export)**. It makes a `ForeverArcade_Transfer` folder on your Desktop, with a copy of the .bat inside. Copy that folder to the other PC (USB stick, OneDrive, anything), run the .bat inside it there and choose **2 (Import)**. It copies the addon, your converted games, sound packs and saves.

The .bat is plain Windows commands with nothing hidden: it doesn't download anything, doesn't use PowerShell and doesn't schedule anything. Open it in Notepad to see everything it does.

## What it plays

- **NES:** 62 mapper types, which covers nearly all US releases and most Japanese Famicom cartridges. The converter tells you if a file uses something else.
- **SNES:** LoROM, HiROM and ExHiROM games, with or without battery saves, 60 Hz and 50 Hz (PAL). All graphics modes 0-7 including Mode 7, hi-res, interlace, mosaic, windows, colour math and HDMA effects. Copier headers (`.smc`) are removed for you. Not yet: cartridges with an extra chip (Super FX, SA-1, DSP-1, S-DD1, CX4, SPC7110 and others); the converter tells you when a game needs one.

## Known limits

- NES sound is rebuilt from pre-recorded tones because WoW can't generate audio: melodies, bass and noise drums play. Sampled sounds (DPCM) are replaced by generic kick, snare and hat hits (`/arcade drums` turns them off), sampled voices are silent, the extra sound chips in some Japanese cartridges are silent, and fast effects can sound a little stepped. Volume follows your WoW master volume.
- SNES sound needs a sound pack (see above). Music plays in mono, echo and reverb are included, and very long notes, slides and fades can be heard as a small step now and then.
- Speed depends on the game and your PC. Busy full-screen SNES effects (rotating Mode 7 floors, wavy photos) cost the most. Flip the **TURBO** switch if a game runs slowly.
- Famicom Disk System games (`.fds`) aren't supported.
- A few rare hardware tricks aren't emulated, so a handful of games may show glitches.

`README.txt` (it comes with the addon) has the full details.

## Your games stay yours

Forever Arcade contains no game data. The `ForeverArcade_…` game folders and `…_Sound` sound packs you make hold data from your own game files, so they stay on your PC: never upload them, post them or add them to this repository. Only convert games you own.

## Credits & license

By **Rose Laine**. Released under the MIT License (see `LICENSE`).
NES and SNES are trademarks of Nintendo; this project isn't affiliated with Nintendo or Blizzard.
