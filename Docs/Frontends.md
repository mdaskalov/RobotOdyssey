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

The images are made in the colour space of the screen the Mac window is on
(`DisplayColours` sets Apple2Kit's `Screen.colorSpace`, again when the window
moves to another screen or its profile changes): the palette converted once.
In another space (device RGB, sRGB) Core Animation converted every new image
on the CPU as it showed it – with the in-between frames about as much as
drawing them (room $02: 13 % → 8–11 % of the app, 2026‑11‑25). The touch and
TV apps keep device RGB.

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

> **Since 2026‑11‑23:** the Swift natives below (movement, input, the
> robot drawing, PLAY_SOUNDS, the plots and lines) are removed: every
> engine routine runs as the original 6502 code, its cycles the Apple's,
> and the only engine natives are DRAW_TEXT (big text too), DRAW_SPRITE_COLOUR
> and DRAW_ROBOTS (since 2026‑11‑26), which say where the code draws (the
> native layer, below). `native_check`, `layer_check` and `robot_check`
> are gone with them. The loader's natives stay. The rest of this section
> describes the earlier design.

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

Rebuilt 2026‑11‑25 (the user's design) on Apple2Kit's natives, which run
where a JSR calls a routine (not where a branch reaches its start), and
its layers (`NativeCall.run(into:)`). Every engine routine
runs as the original 6502 code – memory, registers and cycles are the
original's, the ticks as long as on the Apple; a native only says where
its code draws, and draws the texts in the Mac's font. Reworked again
the same day (the user's design): **one byte at an address**, as on the
Apple – the page in memory is the page the game drew – and each byte has
the layer that wrote it last (Apple2Kit's `DrawTarget`,
`Apple2Machine.layer(at:)`, `HiresScreen.layers`, its Docs/Natives.md).
The machine's (`PageLayers`):

* layer 0, **the page**: what the 6502 code draws itself;
* layer 1, **the texts' layer** (`PageLayers.textLayer`), hidden: the
  texts as the original code draws them, in memory as on the Apple;
* layer 2, **the sprites' layer** (`PageLayers.sprites`): the sprites and
  the robots, drawn by the original code.

The texts' layer is hidden (`Apple2Machine.hiddenLayers`; the user's
design, 2026‑11‑25, in place of `.discard`, under which a robot over a
text read black there and its black covered the Mac's text): the dots its
code lit are black on the page. A sprite drawn over a byte owns only the
dots its code clears or sets; the dots it passes through as they were
(its mask lets them through), the text's and the room's, are transparent
in layer 2 (`passedDots`), the Mac's text showing there; where the
sprite clears or sets them, its pixels cover the text, as on the Apple.
(Until 2026‑11‑25, later, only the text's lit dots were transparent: the
black the sprites' masks passed through around their shapes, in the bytes
they drew, cut the Mac's letters, whose strokes don't lie on the Apple's
dots.) Which dots it passes through, the kit tells by following the bits
through the code's registers (Apple2Kit's Docs/Natives.md, *bit flow*:
every merge of the engine's drawing routines is `(old AND keep) OR
set`), in the same run: memory, branches and cycles are the original's. The same holds for the code's own drawing
over a text (the world's own lines and boxes; the draw phase runs with
`Apple2Machine.call`, so they are followed too). Checked on every room of
the nine worlds (2026‑11‑25, 576 draws through `GameLoop.previewFrame`):
the hidden dots of each page byte equal the dots lit in the draw with the
text's pixels discarded and not in the draw without it (the page the
code would draw on without the text), 117,171 bytes with text dots, 1,109
of them drawn over by sprites, robots or the code's own drawing, none
wrong; in layer 2, 55,338 bytes have dots their code passed through,
249,184 of them black ones (opaque until then), the text's dots always
among them. The canvas shows layers 0 and 1 (`Screen.images` group
`0 ... 1`, the image), over them **the texts** (`PageLayers.texts`, `DrawnText`: what
the text natives drew, as texts, drawn by the Mac in a modern font in a
Canvas in the engine's coordinates scaled to the canvas, in the order
drawn), over them layer 2 (group `2 ... 2`, `NativeDrawing`). Each page
(1 and 2) has its own. The canvas shows the page on screen
(`Machine.shownFrame`, `PageFrame`: the page with its bytes' layers and
hidden dots, and the texts). The thumbnails are the page in memory: the
Apple's text pixels.

* **The natives** (`Native.all`, `Machine.install`):
  * DRAW_TEXT ($A2EA, `DrawnText`), big text too: at the entry the text
    goes among the texts of the page the engine draws on
    (LINE_HIGH_TABLE's); the code then draws on layer 1. DRAW_BIG_TEXT
    ($A3E1) has no native of its own: DRAW_TEXT reaches it by a JMP
    ($A2F6), and natives fire on JSR only.
  * DRAW_SPRITE_COLOUR ($9CC3) and DRAW_ROBOTS of each engine
    (`Native.all(variant)`): the code draws on layer 2. DRAW_SPRITE_COLOUR
    (DRAW_SPRITE in colour X, then a JMP to DRAW_SPRITE, $9CCD) is what
    every coloured sprite goes through: the objects (DRAW_ROOM_OBJECTS),
    the robots' parts, the grab box, the levels' own sprites. No natives
    (2026‑11‑26, the user's findings): DRAW_SPRITE ($AF1F), whose switch
    changed nothing – the JMP doesn't fire it, and its one JSR in every
    world ($A4A6) is big text's, inside DRAW_TEXT; and DRAW_ROBOT_INTERIOR,
    which draws only sprites (the battery, the thrusters, the bumpers, the
    periscope) through DRAW_SPRITE_COLOUR, none of them over a text.
  * **Tail calls** (2026‑11‑26, the user's design): DRAW_SPRITE_COLOUR's
    native fires on a JMP too (`Native.onJump`, Apple2Kit's
    `addNative(onJump:)`, MOS6502's `jumpTraps`; natives are JSR-only by
    default). Many routines draw their last sprite by `JMP
    DRAW_SPRITE_COLOUR`, which a JSR native doesn't see: a sentry's head
    (Level 1's L1_DRAW_SENTRY, its body by JSR), DRAW_GRAB_BOX ($A6F0),
    ENG_DDD0's sprite over the robot the player is in ($DE0D), the
    interior's last parts ($D7CD, $D82F) and the levels' own (Level 1
    $1383 $189A $18AF; Level 2 $1064 $158F $15A4; Level 3 $1096 $929F
    $92C5; Level 4 $16A2; Level 5 $137D $156B $15BD $9015; the toolkit
    $0DC2). Until then they were on layer 0, under the texts. The stack
    holds the caller's caller's return address there, where the routine's
    RTS goes, so the native runs as after a JSR. Checked: all nine worlds,
    60 ticks, natives on vs off: cycles and all 64K equal; over every
    room's preview 64,365 bytes on layer 2, 61,563 JSR-only. No JMPs reach
    DRAW_TEXT or DRAW_ROBOTS.

  A native called inside one of them (big text's letters, the robots'
  sprites) draws where it draws (`Apple2Machine.drawsOnLayer`): big text's
  letters are on layer 1 too. Their cycles count. A native whose routine
  differs from the version's code is left out (`CodeCheck`).
* **Switched off** (by its name, `nativesOff`, `Apple2Machine.switchedOff`):
  the routine draws on layer 0, the Apple's pixels. From the next call.
  The other drawing routines (PLOT, the lines, the tiles) draw on layer 0
  where the code itself calls them.
* **In the sidebar** (2026‑11‑26): each native's switch shows the layer it
  draws on, the layers icon and its number (`Native.layer`; CHAR_OUT's
  letters 1, among the texts), none for those that draw on layer 0 or
  nowhere (the menu's natives, the intro's skip); its help is one line.
  *Layers* lists 0 Page, 1 Texts, 2 Sprites (`PageLayers.all`), each with
  an eye button (`ViewerModel.hiddenLayers`, not kept). A hidden layer
  but 0 is drawn nowhere from the next page on: its natives run into
  `.discard` (`Machine.discardedLayers`), so the page keeps what is under
  them – the black their masks cleared is not there (it was, when the
  image only left the layer's bytes out: memory has one byte an address,
  the room's dots under a sprite gone). The code runs as ever: checked
  2026‑11‑26, all nine worlds, 60 ticks each, layer 2 drawn and
  discarded: cycles and memory outside the pages equal. The thumbnails
  are without the layer too. Till the next page (paused: the next tick),
  and for layer 0, the image leaves the layer out
  (`PageLayers.screen(_:hiding:)`): a hidden layer's bytes keep only the
  dots their code passed through; layer 0 hidden is black, also under the
  others' passed dots and in the texts' bytes. The texts hidden, the
  Mac's texts go.
* **Reading and writing**: the code reads memory as ever – the page as the
  original finds it (DRAW_SPRITE keeps the dots around its shape, `AND`
  mask, `ORA` sprite) – and its writes go to memory, each byte then its
  layer's. Of a byte a layer wrote, the dots its code cleared or set are
  the layer's, black too; those it passed through as they were stay what
  they were (`passedDots`): a robot's black body hides the texts, the
  bytes around its shape show them. The code writing a byte itself makes it
  layer 0's again: Level 5's own code drawing lines over its sprites
  afterwards (HORIZONTAL_LINE, VERTICAL_LINE from $1597/$159A) puts those
  bytes back under the texts, as drawn.
* **When:** a page's texts are emptied, and its bytes made layer 0's, where
  its drawing starts (DRAW_ROOM_TILES draws all of it;
  `Machine.clearLayers`). The machine keeps the texts while a world runs
  (`GameLoop`); the loader has its own (Loader.md: CHAR_OUT). Copies of the
  machine keep them and the layers (the previews). Without them (the map's
  `GameScreen`) the natives' code draws on layer 0.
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
  in the corresponding mode"): layer 2 by Apple2Kit's hi-res renderer
  (`Screen.images`, made once a frame by the viewer's model,
  `NativeDrawing`, not in the Canvas): only the layer's bytes, black
  too (the text dots under them transparent), the rest transparent (the user, 2026‑11‑25, in place of black
  transparent). Their colours are those of the one page layers 0 to 2
  make: a pixel next to a lit one of the page is white; the page's image
  has them too. Fringes, gaps and the half-pixel shift are the Apple's;
  one bitmap, so no seams between sprites at any scale.

Before (2026‑11‑23/24, branch `layers`): the natives trapped their routine's
entry (also where a branch got there), drew from the parameters at the
entry – the sprites by `PageLayers.drawSprite`, the robots by a Swift port
of their drawing (`RobotDrawing`, checked by `robot_check`) on a native RAM
of 64K – and their code ran on memory but out of a shadow of the pages
(Apple2Kit's, gone 2026‑11‑25), which was layer 2. Then, for a day, the
kit's layers were a stack of 16K pages with a written flag a byte over
memory's (`GraphicsLayer`), the code reading through them and the texts'
pixels on a layer of their own: the same address could hold different
bytes on different layers.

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
