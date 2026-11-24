# Switches: original against native, Apple against modern – plan

Thoughts (2026‑11‑03); step 1, the switches, is built (below). The idea: switches in
the *Current Room* panel (now the sidebar's *Native routines*) that turn each native routine on or off, and a modern front
end (the Mac drawing over the page, modern sound) beside the Apple's, so every
improvement can be seen next to the original and compared with it.

## What is there already

The machine already works at the level Mariani does: the game sees the
Apple's hardware and the app shows what that hardware puts out.

* **Graphics:** the game draws into the hi‑res pages ($2000/$4000) and
  flips them ($C054/$C055); the viewer shows the page on screen
  (Apple2Kit's `Screen.image`, colour or mono).
* **Input:** keyboard $C000/$C010, buttons $C061/$C062, paddle timers by
  CPU cycles, the mouse card: Apple2Kit's (`Keyboard`, `GamePort`,
  `MouseCard`); the Mac's keys and mouse and a game controller drive them.
* **Sound:** the speaker's clicks ($C030), to the cycle, made into a square
  wave with the speaker's high pass (Apple2Kit's `SpeakerRenderer`).

What differs from Mariani is only how faithfully the output is shown: the
colours are the four hi‑res colours by palette bit and column parity, not
an NTSC signal. That's a choice for the Apple view (an *NTSC* mode could be
added), not something the switches need.

The screen is shown in the Apple's dots (`Screen.image`, 560 a line, the
14 MHz dot clock; user, 2026‑11‑05): a byte with the palette bit set is
shown a dot later, half a pixel to the right, in colour and mono
(`HiresScreen.dots`; as the video's delayed load does: the skipped dot holds
the one before, the delayed byte's last dot is cut by a byte that isn't
delayed). Each lit pixel's two dots are in its colour (white next to
another lit pixel); every other dot is black, so a colour's pixels stand
apart instead of filling it in (the look the user chose over a filled
one). Thumbnails
(`Screen.thumbnail`, 280 wide) stay filled and unshifted: half a pixel
doesn't show at that size, and separated pixels made small turn into
stripes.

View ▸ Display on the Mac, with the Game menu's Smooth Movement, Tile Grid and Empty
Rooms beside View (the menu over the game on iOS and tvOS;
`Screen.Style`, kept as `displayMode`), has three colourings: *Color* (above; a gap in a colour – an unlit pixel between
two lit ones – in a dark shade of it, `gapShade` 0.4: the user, 2026‑11‑05,
"replacing gaps with color which is not quite black looks better"),
*Color Filled* (the renderer as committed in dc0a06a: gaps filled in the
colour, nothing shifted; checked identical on all 542 room screens) and
*Mono*.

So nothing has to be emulated anew. What the plan needs is a clean line
between two kinds of change:

| | Engine natives | Front end |
|---|---|---|
| where | inside the tick (6502 entry points) | after the tick, on its output |
| contract | memory byte for byte as the original | free |
| switching it shows | nothing but the pace (natives take no cycles: faster, by design) | the improvement |
| checked by | `native_check`, and a live check (below) | the Apple view beside it |

## Switches for the natives

> **Branch `layers` (2026‑11‑23):** the Swift natives below (movement,
> input, the robot drawing, PLAY_SOUNDS, the plots and lines) are removed:
> every engine routine runs as the original 6502 code, its cycles the
> Apple's, and the only engine natives are DRAW_TEXT, DRAW_BIG_TEXT,
> DRAW_SPRITE and the robot drawing (DRAW_ROBOTS, DRAW_ROBOT_INTERIOR; back
> 2026‑11‑23 as traced natives), which draw on the native layer (below).
> `native_check` and `layer_check` are gone with them; `robot_check` checks
> the robot drawing's port. The loader's natives stay. The rest of
> this section describes main.

Built (2026‑11‑03): each native the world's code check allows has a
switch in the sidebar's *Native routines* (its entry point beside
it, what it reproduces in its help), under *Engine* with *All* over them
(mixed while some are off), the loader's under *Loader* (the user,
2026‑11‑05: headers, so it shows which natives the game's engine uses); the names switched off are kept in the user defaults
(`ViewerModel.nativesOff`, `nativesOff`) and hold for every world.

* **Any mix is valid.** A native leaves memory (and registers where callers
  use them) as the original does, so the 6502 code and the native can
  replace each other at any call, in any combination. Each native is one of
  Apple2Kit's hooks on the machine (`Machine.install`), by its name; the
  switches are the kit's (`Apple2Machine.switchedOff`): a native switched
  off stays put in, but the CPU no longer stops at its entry and the 6502
  code runs (since 2026‑11‑14; before, the trap stayed and the native was
  only skipped), and they count from the next instruction: a native runs whole within one, so there is no half
  state to wait for. `native_check` runs a third loop with the natives
  switched at random in the middle of every tick against the original.
* **`uses`:** a switch turns off the entry, not the routines a native
  reproduces. With DRAW_SPRITE off, DRAW_ROBOTS (on) still draws its
  sprites in Swift; only the calls to DRAW_SPRITE from 6502 code run the
  original. The list could show the reproduced routines under each native.
* **`CodeCheck` still decides** what may be on: a routine that differs from
  its fingerprint has no switch (greyed, as now).
* **The engine's natives, and the intro.** The loader's natives (boot ROM,
  RWTS, the drive, the copy checks) stand in for hardware and have no 6502
  code to fall back to. PLAY_INTRO, which steps over Robotropolis' intro,
  has: its switch (under *Loader*, outside *All*) lets the intro play. So
  do the menu's drawing natives, DRAW_PICTURE and XOR_BLOCK (under
  *Loader*).
* **Sound with PLAY_SOUNDS off:** the 6502 loops click $C030 themselves;
  `Machine` records every click in the game too, and the viewer streams
  them to the cycle (Sound.md, *The stream*), so the two can be heard one
  after the other. The tick runs ahead through the 6502 sound as the
  native takes its cycles (`GameLoop.run`), so they sound alike.
* **Pace.** Natives take no cycles (except PLAY_SOUNDS), so turning them on
  makes a tick shorter and *Authentic* pacing faster (READ_INPUT's paddle
  loop alone is about 3,000 cycles; a robot room 6.6 ticks/s against 4.5
  with all off). That is the point of them (the user, 2026‑11‑03): the
  original slows down with many objects in a room. What a tick does stays
  the original's – movement, the robots, the circuits – checked tick by
  tick (`native_check`, the live check).

**Live check** (*Check against original*): a second `Machine` runs the same
world with every native off, fed the same input before each tick, and after
each tick memory, bank 1 and the page are compared – `native_check`'s
lock‑step, live, on what the player does. The first difference shows the
tick, the addresses and the natives that ran in it. It costs one 6502 tick
per tick (about 200 K cycles).

**Enhanced natives** – routines that deliberately do something else (a
fix, a gameplay change) – would be marked as such, off by default; the live
check then shows where they take the game away from the original. The exact
ones stay exact.

## The native layer

Rebuilt 2026‑11‑23 (branch `layers`, the user's design) on Apple2Kit's
shadow of the pages and traced natives. Every engine routine runs as the
original 6502 code – memory, registers and cycles are the original's, the
ticks as long as on the Apple – and only the drawing of three routines is
the Mac's. The canvas shows each page as four layers (reworked 2026‑11‑24,
the user's design: the natives draw on a RAM of their own, as the code
draws on main RAM):

1. **The page**, in memory: byte for byte the original's. Not shown in the
   canvas; it is what the game, the thumbnails and the map see.
2. **The shadow** (Apple2Kit's `Apple2Machine.shadow`, $2000‑$5FFF): a
   second copy of the pages that every write of the 6502 code reaches too,
   byte for byte, but those of a native's code. Shown as the Apple's pixels
   (`Screen.image`).
3. **The texts** (`PageLayers.texts`, `DrawnText`): what the text natives
   drew, as texts, drawn by the Mac over the shadow in a modern font
   (`NativeLayer`, a Canvas in the engine's coordinates scaled to the
   canvas), in the order drawn.
4. **The native page** (`PageLayers.ram`, `NativePage`): the sprites and
   the robots, drawn by their natives on the native RAM – 64K laid out as
   main memory, its hi-res pages the natives' own, the rest a copy of main
   memory taken where a robot native starts (`PageLayers.withRAM`) – byte
   for byte as the code draws them on the page, on black. Over the texts.

Each page (1 and 2) has its own layers 3 and 4; the shadow and the native
RAM hold both pages. The canvas shows the page on screen
(`Machine.shownFrame`, `PageFrame`).

* **The natives** (`Native.all`): DRAW_TEXT ($A2EA, `DrawnText`; not for
  big text), DRAW_BIG_TEXT ($A3E1, reached by DRAW_TEXT's jump for style 2)
  and DRAW_SPRITE ($AF1F, `PageLayers.drawSprite`). Each is a traced
  native that ignores graphics (`Apple2Machine.addNative`,
  `.ignoresGraphics`): at its entry it draws from the parameters
  (`Native.draw`) on the layers of the page the engine draws on
  (LINE_HIGH_TABLE's) – a text on layer 3, a sprite on the native page –
  then the routine's code runs up to its RTS, its writes kept out of the
  shadow. The natives inside one
  (big text's letters are DRAW_SPRITE's, the robots' sprites) run as its
  code. Its cycles count (no `.ignoresCycles`).
* **The robots** (the user, 2026‑11‑23: their animations were hidden under
  their bodies, the window's and the bar's plots and lines on the shadow):
  DRAW_ROBOTS and DRAW_ROBOT_INTERIOR of each engine (`Native.all(variant)`,
  left out where their code or that of the drawing routines they call
  differs), drawn by the Swift port of the robot drawing from main
  (`RobotDrawing`, `RobotDrawing+Graphics`) run on the native RAM: it
  draws on the native page as the code draws on the page, byte for byte,
  over the sprites drawn before it (2.9 µs a call on a 64K copy with the
  bits noted before 2026‑11‑24, 0.7 µs now). The original code then runs on
  the machine as ever. `Data/robot_check.sh`
  compares the port with the code: in every world 1000 calls with the
  robots' state made up at random, memory the same and every bit the code
  changed on the page noted (0 failures, 2026‑11‑23).
* **Switched off** (by its name, `nativesOff`, `Apple2Machine.switchedOff`):
  the routine draws on the shadow as on the page, the Apple's pixels. From
  the next call. The other drawing routines (PLOT, the lines, the tiles)
  always draw on the shadow.
* **Stacking:** the shadow, the texts, the native page (the user,
  2026‑11‑24: "native ram, text, sprites and robots"); the natives' layers
  over the shadow, all of them (2026‑11‑23: "6502 rendered graphics then
  native drawings above"). What the 6502 code draws over a native's drawing
  afterwards lies under it. Sprites lie over every text, not only over
  those drawn before them.
* **When:** a page's layers 3 and 4 are emptied where its drawing starts
  (DRAW_ROOM_TILES draws all of it). The machine keeps the layers while a
  world runs (`GameLoop.keepsLayers`); the loader has its own (Loader.md:
  CHAR_OUT). Copies of the machine keep them (the previews).
* **Texts** in a modern monospaced font, SF Mono Medium (`NativeLayer.font`;
  the other fonts of `TextFont` wait for a settings menu), of the Apple's
  letter size: each letter centred in its cell, its capitals as high as the
  Apple's (7 lines, big text 14) on the Apple's baseline; white (green on
  the monochrome screen), big text in the colour its patterns show. The
  font's own signs become what they show (`DrawnText.characters`): { } ~
  DEL ← → ↑ ↓, ^ a bullet, \` and " the quotes “ ”, ' ’; hyphens next to an
  arrow are its shaft; an accent another text draws over a letter is merged
  into it. The arrows and their shafts come from SF Mono.
* **Sprites and robots** as the Apple shows them in the display mode
  (Color, Color Filled, Mono; the user, 2026‑11‑23: "look like the original
  in the corresponding mode"): the native page (a sprite as DRAW_SPRITE
  draws it, a robot's window and bar over its body as the code draws them)
  shown by Apple2Kit's hi-res renderer as an overlay (`Screen.overlay`,
  made once a frame by the viewer's model, `NativeDrawing`, not in the
  Canvas), every black dot transparent (the user,
  2026‑11‑23: "everything what's black should be transparent": a sprite's
  black pattern pixels, the blanks under the robots' windows). Fringes,
  gaps and the half-pixel shift are the Apple's; one bitmap, so no seams
  between sprites at any scale. DRAW_SPRITE's palette bit in the empty byte
  after a row goes where the native page's byte is 0, as on the Apple
  where the page's is: next to a background the robots' sprites set it
  where the old copy of memory didn't – no pixel differs (the overlays of
  300 lab ticks in every mode, 2026‑11‑24). Next to the shadow's own pixels the
  colours are as on a black page.
* Checked: memory and cycles the same with the layers kept, without them,
  and with the natives switched off, 120 ticks in every world (a scratch
  probe, 2026‑11‑23); with the natives off the shadow is the page.

Before (2026‑11‑05 to 2026‑11‑23, on main): the natives drew in Swift in
no time, the plots and lines were on layer 3 too, and layer 2 was rebuilt
from the writes' changed bits with the writes between the drawings kept in
order (`PageWrites`, `LayerPixels`); *Smooth* showed in‑between frames.

### More on layer 3

No SpriteKit or GameplayKit (the user, 2026‑11‑05): the native layer is
drawn by the Mac in the canvas, over the Apple's pixels. Next:

* **More routines drawing on it**, each where it is called: the tiles
  (SET_TILE_COLOURS) – and then the robots as robots, not as their sprites
  and lines, the wires as wires.
* **New drawings of the sprites**, by the rows drawn and the colour.
* **What is still drawn outside:** the worlds' own code that writes the page
  (found by the same kind of check: what layer 2 still has once every
  engine routine draws on layer 3).
* **Comparing:** *Split* (the page and the layers side by side) and
  *Overlay*, from the same tick.

## Sound

* **Speaker** (now): the clicks as the Apple's speaker makes them.
* **Modern:** the native PLAY_SOUNDS knows which sound plays (the 37 of
  `GameSounds`), so a synthesized or sampled version can play at the same
  moment. Output only: the game still waits the sound's cycles, as on the
  Apple, whichever is heard.

## Input

Input stays at the devices (keyboard, paddles, buttons) for both views:
the game is the same whichever front end is on, so comparing them is fair.
Modern input is mapping onto those devices (held keys, the controller –
done). Anything that goes around READ_INPUT (pointing where to walk, say)
changes the game and would be an enhanced native.

**The mouse** is the game's own: an Apple mouse card (Apple2Kit's `MouseCard`, slot 4)
for the mouse mode Robot Odyssey has (INPUT_DEVICE 2, Engine.md "Input"),
so everything but taking the Mac's mouse is the game's code (the user,
2026‑11‑04, after trying drags: moving objects was cheating everywhere,
the drag kept the button from being the game's, an open toolbox's labels
and tools stayed behind).

* **Taking it:** in *Play*, a press of ⌘ alone (down and up, nothing in
  between) while the canvas has the keyboard – the only way in and out
  (the user, 2026‑11‑04: no click on the player, no hand pointer). The
  pointer hides and is held where it is (`MouseCapture`:
  `NSCursor.hide`, `CGAssociateMouseAndMouseCursorPosition`); the mouse's
  motion and its left button go to the card, no view sees them. ⌘ alone
  again gives it back, and so do leaving *Play*, another window or app
  coming up, the loader taking over (its prompts may want the pointer), a
  restart; the pointer comes back on the player
  (`CGWarpMouseCursorPosition`).
* **The card** goes in where the next tick starts (`GameLoop.mouse`,
  `Machine.plugMouse`), Apple2Kit's card in slot 4 enabled
  (`Apple2Machine.mouseEnabled`): its ROM page at $C400 (the Pascal bytes, the
  mouse's ID $C40C = $20 and $C4FB = $D6, the firmware's offsets), the game
  told as DETECT_JOYSTICK tells it when it finds one (INPUT_DEVICE 2,
  SLOT_POINTER $C400), and the game's own set‑up run (SET_UP_MOUSE $AC76:
  MOUSE_SLOT, SETMOUSE, CLEARMOUSE, CLAMPMOUSE, HOME_MOUSE; registers and
  cycles put back). It comes out where a tick starts once the mouse is
  given back (not halfway through READ_INPUT's calls), and as the world
  hands back to the loader (before a save): INPUT_DEVICE and SLOT_POINTER
  as they were, the slot empty. While the mouse stays taken it goes in again
  in the next world's first tick. INPUT_DEVICE is set only while the card
  is in, so a game controller still works the rest of the time
  (DETECT_JOYSTICK prefers the joystick, which the mouse mode doesn't read).
* **Walking:** every tick READ_DEVICE reads the card (READMOUSE): its
  position, the motion since the last tick, halved, is the move
  (READ_MOUSE), at most 7 across and 15 up or down (LIMIT_MOVE), stopped
  at walls (not with WALLS_ON 0), kept on the screen, through exits; then
  the mouse goes back to (0, 0) (POSMOUSE). Motion past the limit is lost:
  the player is never faster than by the keys, the original's pace, with
  its walking frames, its carrying (CARRY_WIRES by KEEP_MOVE) and the
  sentries as ever. The motion is the canvas's: a unit across is 4 image
  pixels, up or down 2, in points at the canvas's size, 2 counts a unit
  (what is less than a unit waits for more, `ViewerModel.moveMouse`). The
  keys walk too: in the mouse mode a movement key typed comes first.
* **The button** is BUTTON_A (READ_MOUSE) for one tick per press, held or
  not, as the space key's: take, drop, take out of the toolbox, the remote,
  the soldering pen (a click on a pin, walk, a click on the other). The card
  reports a press at the first read after the button went down only and
  never sets status bit 6 (down at the last read), which READ_MOUSE takes
  as down too (2026‑11‑04, the user: presses came double): the card's
  `reportsClickOnce`, which `Machine` sets (the real card's bits are
  Apple2Kit's default, 2026‑11‑09). The game reads a
  button down over two ticks as one press held, and a press held on a pin
  with a wire cuts the wire and then starts a new one there: SOLDER_TOUCH's
  UNSOLDER leaves GRAB_STATE at 1 and SOLDER_WIRE takes it as a new press in
  the next tick (with the card's real status every click would). A held
  joystick button would do the same (the controller's buttons stay down
  while held). The drag from pin to pin that pressed again on release is
  gone too: a click's wobble of a unit made it a second press.
* **Selecting** takes Option or Control: an Option‑ or Control‑click
  selects what is there.

The firmware is Apple2Kit's (its Hardware.md "Mouse"): the AppleMouse II's
routines (CALL_MOUSE jumps to $C400 + the offset in the table at $C412 + Y;
the machine runs them and returns like RTS, carry clear, no time taken),
answered through slot 4's screen holes (text page 1, empty in every world),
with the card's interrupts (the game uses none: mode 1). CLAMPMOUSE's bounds come from
slot 0's holes; the game's have high bytes 0 ($00E4–$001C across,
$00C4–$003C up and down), read as signed bytes (−28…28, −60…60). The halving
(HALVE_MOUSE_MOVE) skips only a IIc ($FBC0 = 0); in every world that byte
is language‑card RAM and not 0. Checked headless by `Data/mouse_check.sh`
(v1.0 and v1.1).

The drags this replaces (2026‑11‑03: the player and the objects it could
take moved to the pointer at once, wires and all; the pen's tip at the
pointer) are on the branch `snapshot/mouse-drag`.

## Order

1. Switches per native, taking effect at the next instruction – done.
   The texts in a modern font – done; since 2026‑11‑05 the native layer
   (texts, sprites, plots and lines, "The native layer").
2. The live check against a machine without natives.
3. More routines on the native layer (the tiles, the robots, the wires);
   find what draws outside them.
4. New drawings of the sprites; *Split* and *Overlay*.
5. Modern sound by sound number.
6. Natives for the carrying and the wires: MOVE_LINKED_OBJECTS/FOLLOW_LINK
   ($9C53/$9C88, engine main), then CARRY_WIRES in each engine (levels
   $B8E6, kit $F367, lab $F0A0, ~1.3 KB each with the gates' and chips'
   pins and UNSOLDER) and the soldering (TIP_ON_PIN, SOLDER_WIRE,
   SOLDER_TOUCH), each against the original by `native_check` (random held
   objects, wires and moves).
7. ~~The natives' cycle counts~~ – dropped (2026‑11‑03): natives make the
   game faster on purpose; only what a tick does must stay the original's.
