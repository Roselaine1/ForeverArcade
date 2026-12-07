# Forever Arcade: the TV standing on a console

Date: 2026-12-07. Status: proposed, waiting for Rose's approval.

## Intent

The Forever Arcade window is small (the picture is 1.5x by default, and the button row and
status line take room under it). Rose wants the emulator inside the retro monitor she has in
Tides Aloft, and she wants it thematic: every control becomes part of the hardware. She picked
"the TV standing on a console" from the mockups (option B), and asked that the console show the
name of the system it is playing, in shorthand ("NES", "SNES"), not a logo.

Success: a much bigger, sharp picture that feels like a little TV on a console, with the same
frame rate as 1.6.0 (95 fps flying into Wetlands in the rain, 90 before 1.6.0 dropped to 30).

## Goals

- **Picture size:** the biggest whole-number size that fits the screen by default (3x on 1080p,
  4x on 1440p), always sharp; the resize grip snaps to whole sizes; F11 switches to full screen.
- **The monitor** is the Tides Aloft casing, with everything that comes with it:
  - beige, charcoal, black or "off" (no casing)
  - the power button, with the screen-collapse effect when it switches off and the reverse when it
    comes back on
  - the status light: green while playing, amber when paused, dim during the power effect
  - optional scanlines over the picture
  - "FOREVER ARCADE" on the nameplate
  - a volume knob on the bottom strip, left of the vents: click it to mute or unmute
- **The console** stands under the monitor, in the same colour as the casing. Its front has:
  - **System badge:** "NES" or "SNES" in plain raised capitals, matching the game that is in.
    It is empty until a game is loaded.
  - **Cartridge slot** in the console's top edge, in front of the TV (Rose asked for the cartridge
    to animate going in). Click the slot or the cartridge to open "Your games" on the screen.
    - **Going in:** when a game is picked, its cartridge, with the game's title on the label,
      appears above the slot and slides down into it, speeding up. It lands with a small clunk:
      the console dips a pixel and a WoW click sound plays. Then the badge changes to NES or SNES
      and the TV switches on with the reverse screen-collapse effect, and the game starts.
      About a second in all.
    - **Coming out:** picking another game first lifts the old cartridge out of the slot and away,
      then the new one goes in.
    - **While a game is in,** the top of the cartridge, with its label, stays sticking out of the
      slot. With no game in, the slot is empty.
  - **Status display:** a small green display showing the state ("PLAY 98%", "PAUSED",
    "CLICK SCREEN TO PLAY", "ESC RELEASES KEYS") and short messages for a few seconds ("SAVED",
    "LOADED", "NO SAVE YET", "COMBAT: KEYS RELEASED").
  - **RESET, PAUSE, SAVE, LOAD** buttons, which press down when clicked.
  - **TURBO switch:** the current Fast mode (every other line drawn, doubled).
  - **Controller ports 1 and 2:** port 1 always has a controller plugged in. Clicking port 2
    cycles through empty, a second controller (two players) and, for NES games only, the light gun.
- **Right-click menu** (on the screen, the casing or the console) with everything, including the
  things that have no part on the hardware: casing colour, scanlines, effects (the power and
  cartridge animations; on by default), full screen, picture size
  (auto or a fixed size), drums, two players, light gun, show the key bindings, hide the minimap
  button.
- **Keys while the game has the keyboard:** F5 save, F9 load, F11 full screen. Everything else is
  unchanged: Esc releases the keyboard, entering combat releases it, and clicking the screen
  takes it.
- **Full screen:** the picture fills the WoW screen at the biggest whole size, centred on black,
  with no casing or console. Messages show as green on-screen text in the top-left corner, like an
  old TV, and the right-click menu and keys still work.

## Non-goals

- No change to the emulators, sound, the converter or the transfer tool.
- No Nintendo logos, and no look-alike shapes of real consoles: the console is an original,
  generic design, and the system name is plain shorthand lettering.

## Anti-goals (a failure even if it works)

- Any frame-rate cost. The casing and console are still pictures: nothing in them runs every
  frame, except the power and cartridge effects while they play. The status display only changes text when the
  state changes or every 2 seconds for the speed.
- A blurry or shimmering picture: no in-between scales in the window, and every edge sits on a
  whole screen pixel.
- Breaking what works: light-gun aiming, keyboard capture and Esc, the combat release, save
  states, battery saves, sound packs, gamepads, two players, or installing from a GitHub Desktop
  clone.
- Text that becomes huge or tiny: "Your games", tooltips and the menu keep normal WoW text sizes
  at any picture size.

## Constraints

- WoW: Forever client: Lua 5.1, Classic-era frame API (`SetResizeBounds` may be missing, so fall
  back to `SetMinResize`/`SetMaxResize`), power-of-two TGA textures from the addon folder.
- The casing art and its layout table come from Rose's Tides Aloft (`Bezel/*.tga`, `Bezel.lua`;
  original art made for that addon). They are copied into `Media/Monitor/`.
- The console art is new and original, drawn by a script in `tools/` (one set per casing colour),
  so it can be redrawn and stays in step with the casing.
- New dev files (this `docs/` folder) are added to `.gitattributes` as `export-ignore`.
- Tests use only public test ROMs and homebrew.

## Approaches

Layout (Rose's pick):

1. **The console built into the TV**: the cartridge sticks out of the top of the monitor and
   the controls sit in the casing's bottom strip. It's compact, but the strip is cramped: at
   small sizes, the controls would have to move into the menu.
2. **The TV standing on a console** (picked): it has room for a cartridge door, a status display
   and proper buttons. The window is about 100 pixels taller.
3. **Today's WoW button bar under the monitor**: the smallest change, but not thematic. Dropped.

How the console art is made (my call):

1. **Baked textures drawn by a script, with WoW text only where it changes** (picked): the
   badge, the cartridge label and the display use WoW text. It matches the casing's lit,
   textured plastic.
2. **Built in Lua from flat colour rectangles**: no new image files, but it looks flat next to
   the casing. Dropped.

## How it works (decided)

- **Window scale:** one frame (the window) holds the picture, casing and console. Its scale is
  set so one game pixel is exactly n screen pixels, picking the biggest n that fits (the Tides
  Aloft `ChooseScale`). The fit counts the casing and the console. The casing and console are
  sized in design units, so they look the same thickness at any picture size.
  - When the picture is too narrow for the console's parts (small sizes), the casing and console
    shrink together with it rather than dropping parts.
- **Screen:** 256x240 always. SNES pictures of 224 or 239 lines stay centred, as now.
- **Saved settings** in `ForeverArcadeDB`: `casing` (beige, charcoal, black, off; default beige),
  `scanlines`, `fullscreen`, `pixelScale` ("auto" or a number), `winPos`. The old `scale` and
  `pos` are dropped; the window starts centred once.
- **Cartridge timing:** the game is created while the cartridge goes in (any load error shows on
  the display as "BAD CARTRIDGE" and the cartridge comes back out); it starts running when the
  TV has switched on. In full screen, or with effects off, the game starts straight away.
- **Power button:** like closing the window today (it pauses and saves the battery save), with
  the screen-collapse effect. Reopening plays the switch-on effect.

## Left to the builder

- Exact positions and sizes of the console parts, their art details and the display font
  (WoW's own fonts only).
- Where the right-click menu lives in code (WoW's modern menu when there is one, with a plain
  list as the fallback, as in Tides Aloft).
- How the tests render screenshots of the mocked window for checking by eye.

## Testing

- **Mocked WoW layout:** at 768p, 1080p, 1440p and 4K, and at each UI scale, check that:
  - the picture is a whole size;
  - the window stays on screen;
  - the console parts sit inside the console and don't overlap.
- **Controls:** clicking every part and menu entry does what its old button did.
- **Light gun:** aim hits the right game pixel at 2x, 3x, 4x and in full screen.
- **Full screen:** on and off, with the window coming back where it was.
- **Existing tests** still pass. Rendered screenshots of the window in all three colours are
  checked by eye, with an NES and an SNES homebrew loaded.
