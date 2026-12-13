# Robot Odyssey – Swift port: findings and plan

Reverse engineering of *Robot Odyssey I* for the Apple II (The Learning
Company, 1984), working from the original disk images, with the goal of a
faithful Swift version.

| Document | Contents |
|---|---|
| [DiskLayout.md](DiskLayout.md) | disks and versions, the custom loader, every file on the v1.x disks, saved games |
| [WorldFormat.md](WorldFormat.md) | the world image $6000‑$94FF: objects, sprites, rooms, walls, texts, wires, colours, font, exact drawing rules |
| [Engine.md](Engine.md) | memory map, the main loop (tick), draw phase, timing, the hybrid engine, porting strategy |
| [Robots.md](Robots.md) | robot drawing ($D2BC/$D72B): robot state, the three engine builds, the random generator, verification |
| [Sound.md](Sound.md) | the sound player: the queue, tone and noise loops, every world's sounds, the native port and the speaker |
| [CopyProtection.md](CopyProtection.md) | the copy protection: the E7 bitstream on track 1, the checks, the flag that turns off the soldering pen, the cracked dumps |
| [Loader.md](Loader.md) | the loader in the app: boot stage 2, the loader and the menu as 6502 code with a native boot, RWTS and disk drive; the storage disk; following the game into the next world |
| [Symbols.md](Symbols.md) | the symbol maps: how the code is shared between worlds and versions, names and addresses, the loader's code check, mapping a new routine, the `.sym` files in Mariani's debugger |
| [Frontends.md](Frontends.md) | plan: switches for the natives with a live check against the original, the native layer (the Mac drawing the texts, sprites, plots and lines over the rest of the page) beside the Apple's, modern sound |
| [Codebase.md](Codebase.md) | the Swift sources: packages and targets, each folder and file, how a room gets from the disks to the canvas, what was cleaned up and what is left |
| [../Data/README.md](../Data/README.md) | the Python tools, extracted data, Mariani symbol files |

## Current status (2026‑11‑01)

* **Viewer app** (macOS, SwiftUI): opens the v1.0/v1.1 disk images and storage
  disks, shows all nine worlds and the saved games room by room, with
  the sidebar's *Current Room*, hover read‑out and exits; the rooms in an 8×8 grid or on a map
  of how they connect.
* **The game runs and can be played.** Each world's main loop
  runs on the 6502 emulator as in the game, tick after tick at the original
  speed (4‑7 ticks/s, paced by CPU cycles at 1.0205 MHz): robots, circuits
  and the worlds' own code animate. Any room can be watched. With *Play*
  the keyboard goes to the game (I J K M or the arrow keys, space, `?`,
  Esc…) and the view follows the player. Each version's disks have a game
  of their own, started in its Level 1 (or another of the menu's worlds)
  and kept while another is played; at launch Level 1 of the newest
  version is selected (2.0, then 1.1, then 1.0). Each tick's page is on screen as
  the tick starts (a tick earlier than on the Apple). (*Smooth*, the
  in‑between frames, is gone on branch `layers`.)
* **The loader runs** (Loader.md): where a world hands back to it, the
  Apple boots again and boot stage 2, the loader and the menu run as 6502
  code, with natives for the boot ROM, RWTS on a disk drive (the program
  sides, a storage disk) and the copy checks. The next level, the menu and
  its worlds, saving and restoring games, loading and saving chips work as
  on the Apple, prompts included; the viewer follows the game into the
  world the loader starts. Saved games go to `save.dsk` (or the first
  storage disk loaded; made if there is none), kept in the app's
  Application Support folder and loaded from there at launch.
* **Input:** the Apple's keyboard, joystick (paddle timers by CPU cycles),
  buttons and mouse card are Apple2Kit's; the viewer uses the keyboard and a
  game controller as the joystick (the further the stick is pushed, the
  faster the player moves, by the game's own joystick table). The mouse
  (Frontends.md "Input") is an Apple mouse card (Apple2Kit's `MouseCard`, slot 4) for
  the game's own mouse mode: in *Play* a press of ⌘ alone hides the
  pointer, the mouse walks the player at the game's pace
  (at most 7 across and 15 up or down a tick, walls stop it), its button is
  the game's, one tick per press as the space key (take, drop, the
  toolbox, the remote, the soldering pen); ⌘ gives it back.
* **The 6502** (the `MOS6502` package, github.com/mdaskalov/MOS6502, with its
  README; in the project since 2026‑11‑03): the NMOS 6502 as AppleWin/Mariani runs it – all 256 opcodes,
  the undocumented ones too, as `Opcode` values (no more parsed table),
  AppleWin's cycles, each read or write on its bus cycle. Against
  AppleWin's own `cpu6502.h` (the package's `Data/cpu_check.sh`): 2.56 M random
  instructions identical but where AppleWin's results aren't the 6502's
  (DCP/ISC's carry on a wrap, ARR in decimal mode; those match Tom Harte's
  SingleStepTests).
* **Hybrid engine:** level and room code always runs as original 6502 code;
  ported to Swift so far: the robot drawing, the input (READ_INPUT,
  DETECT_JOYSTICK and the levels' player routines), the object motion (moving objects across
  rooms, walls, screen edges, Engine.md "Input") and the sound player.
  Each native has a switch in the sidebar's *Native routines*
  (under *Engine*, with *All*; the loader's under *Loader*), kept between launches; off, the original code runs there from the
  next instruction on (Frontends.md). The loader's intro skip (PLAY_INTRO)
  has one too: off, Robotropolis' intro plays as on the Apple. The menu's
  drawing (DRAW_PICTURE, XOR_BLOCK) runs as natives too, so the intro's
  tunes don't wait for its pictures (Loader.md), and the loader's texts
  (CHAR_OUT) are on the native layer (since 2026‑11‑20).
* **Since 2026‑11‑23:** every engine routine runs as the original 6502
  code, memory, registers and cycles the original's: the game runs at the
  Apple's pace. The Swift ports of movement, input, the robot drawing,
  PLAY_SOUNDS and the plots and lines are removed, with `native_check`,
  `layer_check` and (2026‑11‑25) `robot_check`. The loader's natives stay.
* **The native layer** (Frontends.md, 2026‑11‑25): Apple2Kit's natives run
  where a JSR calls a routine and say where its code draws. Each page in
  three layers – the page in memory (the Apple's pixels without the
  natives' drawings), the natives' texts drawn by the Mac at its
  resolution in a modern monospaced font (SF Mono Medium) at the Apple's
  letter size, and over them the sprites and robots as their original
  code draws them, on a layer of their own, shown as the Apple shows them
  in the display mode, the bytes it wrote opaque. Each has its switch in *Native routines*, marked; off, the Apple's
  pixels.
* **Sound** (Sound.md): PLAY_SOUNDS runs as the original 6502 code (on
  main a native until 2026‑11‑23), its clicks recorded to the cycle; the
  game waits while a sound plays, as on the Apple. The viewer makes the
  speaker's sound from the clicks (Machine ▸ *Sound*), streamed to the
  cycle as the machine runs, so every click keeps its time
  (since 2026‑11‑03; before, the loader's were played a tune at a time once
  it had ended, seconds after its picture).
  The 37 sounds of the worlds' tables are named in `GameSounds`.
* **Copy protection** (CopyProtection.md): the worlds skip the soldering
  pen unless the loader's flag says the disk passed the check; the app
  loads every world with the flag set, as an original disk does.
* **Symbol maps** (Symbols.md): every address the Swift code uses is in
  `RobotOdyssey/Symbols`: what every world has in `GameSymbols`, each
  engine's own in a class of it (`LevelsSymbols`, `KitSymbols`,
  `LabSymbols`), the loader, Level 1's code; the native routines use the names
  (`m.robotX = m.objX[body]`) and the Mariani `.sym` files are written from
  the maps. The loader tells the version by its file table and, loading a
  world, checks the fingerprint of every routine a native replaces: a
  routine that differs (a modified disk) runs as 6502 code, an unknown
  version runs on the original code only. What a map is made of (the kinds
  of symbol, a place per variant, fingerprints, memory by name, the `.sym`
  writer) is Apple2Kit's since 2026‑11‑14, for other games too; the app
  takes the kit from the working copy beside it (`../Apple2Kit`, a local
  package) while that part of the kit is being made.
* **Verified (main, before branch `layers`):** every native routine against the original code
  (`Data/native_check.sh`, removed on `layers`), per drawn room, per direct call (memory, and
  registers and flags for the routines the worlds' code calls; cycles and
  speaker clicks for the sound) and over whole ticks with and without input:
  v1.1 542 frames, 360 ticks, 2,700 ticks with input, 45,480 calls (1.17 M
  clicks); v1.0 with the two saved games 670 frames, 440 ticks, 3,300 ticks
  with input, 56,120 calls (1.44 M clicks) – all identical.
* **Saved games** are read as RESTORE_GAME restores them: the header is a
  slot's last page (until 2026‑11‑01 the page before the slot was read),
  the engine and the level code come from the program disk
  (DiskLayout.md). `Data/loader_check.sh` checks the loader: next levels,
  menu, save, restore (equal to `WorldBuilder`'s saved game after a tick),
  a new storage disk, the intro played (its tunes streamed as the viewer
  does them), the game's sounds played as the viewer does (no pause, no
  click), the menu's drawing natives call by call, the loader's texts on
  the native layer; v1.0 and v1.1.
* **Next:** porting the tick's engine routines one by one (grabbing, linked
  objects, robots, wires, gates, chips), each checked tick by tick against
  the original.

## What we know so far

* **Easter egg:** Ctrl‑A, Ctrl‑L, T (capital) typed in the menu make Ctrl‑E
  turn the walls off and on for the player in levels 1‑5 (taking or putting
  down a tool turns them back on; Robot Anatomy has Ctrl‑E without the code).
  Engine.md, *Easter egg: walking through walls*. It works in the app: with
  *Play*, Esc Esc in a level, the code in the menu, then Robotropolis.
* **Level 1's black crystal** (object $04, room $07) is black on the black
  floor, so it can't be seen; brought to the Ampire Bot (Level 1's code, not
  an object) it stops the bot for good, as the *?* hint says (“Black
  crystals foil Ampire Bots”). Engine.md, *Level 1: the Ampire Bot*.
* The disks have **no DOS**. A track‑1 loader ($4A20) loads files by
  (track, sector, address, length) from a table. All files and their load
  addresses are known for v1.0/v1.1, both sides.
* A **world** is one memory image at $6000‑$94FF with the same layout for
  levels, tutorials, the lab and saved games: 256 objects, 64 sprites, 64 rooms
  (links, colours, 20×12 wall bitmap), 128 texts, robots and wires.
* **Levels 2‑5 are not stand‑alone.** They load only rooms and texts. The
  objects carry over from the previous level, rearranged by that level's
  exit code. We rebuild them by running that code on a 6502 emulator.
* Each world comes with its own **6502 code** (main loop, puzzles,
  animations) at $0803 and $8EF0; the engine itself is shared: engine main
  ($9500‑$B7D6) is one file for every world and version, the rest comes in
  three builds (levels, Robot Anatomy/Toolkit, lab) of the same code with
  the variables elsewhere, and v1.0 differs from v1.1 only in the language
  card's $D000 bank, by a few shifted routines (Symbols.md).
* **Rendering is solved exactly.** Walls, sprites, texts and the L‑shaped
  wires match the original drawing routines byte for byte (all 64 rooms of
  the save state, run on the emulator).
* **Timing:** one main‑loop iteration is one tick. There is no vertical‑blank
  sync, so the original runs at about 4‑7 ticks/s depending on the room.
  Circuits only depend on the per‑tick update order.
* Saved games (storage diskette) are fully decoded and can be viewed and run.
* **After loading, the loader sets up the chips** (8 chip programs in
  language‑card RAM, a chip table at $F008); without that the chip
  interpreter never ends a tick. Restoring a game puts the chip table and
  four engine variables back from the save's header (DiskLayout.md).
* With no joystick plugged in, the engine plays by keyboard (it tests the
  paddle timer at $AC24) but keeps reading the paddles, and switches to the
  joystick when they change. Keys move the player by one step a tick
  (7 across, 16 up or down, 1 with Ctrl); the movement keys are a table
  each world sets (Engine.md "Input").
* **Hybrid engine.** The original code runs on the 6502 emulator with the
  language card; engine routines are replaced by native Swift routines one at
  a time, each bound to the MD5 of the code it replaces and checked byte for
  byte against it. The robot drawing is the first (Robots.md); level and room
  code stays original. The viewer runs each world's main loop and shows any
  room as the world's own draw phase draws it, so robots, puzzle sprites and
  code rooms look and move as in the game.

## Plan

**Phase 1 – data and viewer (done)**
- [x] disk access with the game's sector order, file table, world catalog
- [x] world format, extraction script, JSON/PNG output
- [x] 6502 emulator (Python and Swift) for level transitions and tests
- [x] Swift viewer: open the .dsk images (and storage disks), browse worlds
      and rooms by number, follow exits, inspect objects/texts/wires
- [x] Mariani symbol files
- [x] the loader's set‑up after loading (chips, chip table), restoring saved
      games (header), v1.0's file lengths

**Chip view (viewer, planned)** – a *Chips* section below the rooms. The
chips are netlists without coordinates (the lab's placement is lost when a
chip is burned), so it comes in two stages:
- [x] stage 1 (v2.0) – the details' *Chips* and `ChipView` over the room
      (Engine.md, *Chips*, *In the viewer*); v1.x needs `ChipSymbols` in
      its maps. Was planned as: a Swift parser for the chip bytecode
      (`Data/ro_chip_disasm.py` as reference, checked against
      `Data/Extracted/v1.1/chips.txt`); the 8 chip slots as 8‑pin boxes
      (directions from $F008, live pin values, empty slots greyed); the
      selected chip's parts in program order like `chips.txt`, every input
      and output with its live value, nested chips foldable. Inputs are bytes
      inside the program, so in *Game* mode re‑reading $D000‑$EFFF (bank 1)
      each tick animates it. Doubles as the reference view for porting $F56B.
- [x] stage 2, first version – a schematic with automatic layout (no
      timing shown yet). Was planned as: after $F56B is understood, a
      schematic with automatic layout
      (layers left to right from the input pins, feedback cut at the
      flip‑flops, fewer crossings, nested chips as boxes), showing the timing
      too (the extra tick across a nested chip's pins)

**Phase 2 – understand the engine**
- [ ] name every routine of the tick (start from `RobotOdyssey.sym`)
- [x] robot drawing: exteriors and interiors in all three engine builds
- [ ] robots: thrusters, bumpers, grabbers, antennas, batteries (behaviour)
- [ ] circuits: gate types ($8CB7), flip‑flops, chips and burning (lab),
      the $7780 table and the chip pin lines ($8A82) – known so far: 8 chip
      programs at $D000 + $400n, run up to opcode 7 by $F56B; their bytecode
      (PC CHP format) and the pin direction table $F008 are decoded
      (Engine.md "Chips", `Data/ro_chips.py`); v2.0's interpreter read
      and mapped, the lab's burner mapped (v2.0, `InnovationLab20Symbols`)
- [x] the burner in reverse (v2.0, native BURN_BUTTON): a chip with a
      program in the socket and an empty prototype – the burn button builds
      the chip's circuit in the prototype from the toolbox's parts, nested
      chips burned into empty chips; aborted with *CHIP TOO COMPLEX* and
      nothing changed when it can't be done; the prototype's body flashes
      as a burnt chip does (BURN_FLASH in Swift), the circuit appearing
      after the last flash; Wipe (Chips pane) empties the chip chosen
      last: the prototype into the toolbox, a chip by BURN_EMPTY_CHIP; the
      prototype shown in the Chips pane as a burn of it would make it now
      (the burner's compile on a copy); BURN_BUTTON and BURN_FLASH
      switchable in the natives list (Engine.md,
      *Reverse burning*; `Data/reverse_burn_check.sh`)
- [x] input: keyboard, joystick, buttons, movement keys (Engine.md "Input")
- [x] object motion: moving across rooms, walls, screen edges
- [ ] player: grabbing, entering robots, remote control/solder pen
- [ ] level scripts: what each world's $0803/$8EF0 code does
- [x] v2.0 disks (other loader and engine layout): its loader runs with
      natives of its own (Loader.md, *Version 2.0*), its worlds built by
      running the loader's scripts (`WorldBuilder20`), its engines' symbols
      carried over from v1.1 (`Data/ro_port20.py`); all 14 worlds run,
      natives included; Robotropolis Preview with its own engine's map
      (`Preview20Symbols`, the kit's code found where it moved) and its
      tick, which its demo engine calls, as the main loop (DiskLayout.md,
      *Robotropolis Preview*), without natives (its windows draw over the
      sprites on the page) and shown as it starts but in Play, where its
      demo runs from its start each time the world is chosen; its storage disk (`save-2.0.dsk`): saving, *C*,
      restoring from the menu, its saved games in the sidebar
      (`WorldBuilder20.savedGames`, the loader's restore); the loader's
      texts on the texts' layer. Not yet: chips on a v2.0 storage disk run through the loader's
      own code but aren't checked

**Phase 3 – port the game logic**
- [x] `Machine`: original code on `CPU6502` with language card banks, soft
      switches and native routines (traps); each world's draw phase runs
- [x] whole ticks on `Machine` (`GameLoop`, the reference engine): every
      world's main loop runs as in the game – without input so far
- [x] input: keyboard ($C000), joystick (paddle timers) and buttons in
      `Machine`; the world's exit to the loader stops `GameLoop`
- [ ] native Swift engine, routine by routine – done: robot drawing, input
      (READ_INPUT, the levels' player routines), object motion
- [x] per‑routine checks: native vs original on random states and every
      drawn frame (`Data/native_check.sh`)
- [x] lock‑step over whole ticks without input: native vs original, memory,
      bank 1 and screen after every tick (`native_check`, 40 ticks per world)
- [x] the same with input sequences (keys, joystick, buttons; 300 ticks per
      world) – this is what guarantees that circuits behave identically
- [x] natives take no cycles (but PLAY_SOUNDS): faster where they run, by
      design (2026‑11‑03); what a tick does stays the original's
- [x] tick pacing: authentic (cycle based, in the viewer)
- [ ] tick pacing: fixed rate, fast

**Phase 4 – the game**
- [x] keyboard (viewer *Play*)
- [x] sound (Sound.md)
- [x] menu, level changes, save/load (the original loader, Loader.md)
- [x] game controller as joystick
- [ ] optional extras: larger window, zoom, better colours, debugging tools

## The viewer app

Open the side A and B images (or the folder) with *Open Disk Images…* or by
dropping them on the window; storage disks with saved games can be added.
The app remembers the disks (macOS). At launch it first loads the storage
disks the game wrote (the app's copies, Loader.md), then every disk image in
`RobotOdyssey/Resources/` (any format Apple2Kit reads: .dsk/.do/.po, .nib,
.woz; bundled with the app, ignored by git – locally
`diskA/B/C-2.0.woz`, v2.0's woz-a-day sides; v1.1's
`diskA-1.1.dsk`/`diskB-1.1.dsk`, the 4am crack, are opened from the disk
folder), then the remembered disks; a storage disk
of a name already loaded is left out. Each
version keeps one side A and one side B: the first one loaded wins, later
sides of the same version are ignored (listed under *Notes*). Without disks
the window shows the game's title screen (`Data/ro_title.py`); the app icon is
robot 2, Scanner, the blue one, as the engine draws it (`Data/ro_icon.py`). The window is the game with one
sidebar on the left (`Sidebar`, View ▸ Sidebar ⌘1): *Current Room* (the room's
properties, then its lists as lines), *Game*, the disks' worlds with the
selected world's lists as lines under *World*, and *Native routines*. Each
line names a list and how many there are in it; choosing it shows the list
in the details below the canvas (`WorldPanel`, View ▸ Details ⌘2 or its ✕),
one at a time, its header staying on top as it scrolls. Pick a world in the
sidebar and a room in the world's *Rooms*: *Rooms* – *Grid* shows all 64 rooms (room *n* at column
*n*%8, row *n*/8), *Map* shows the rooms as they connect (`WorldMap`),
zoomable, with each room's number on it; *Wall types* – the tile patterns of
the rooms' walls and floors (the engine's colours, 8‑$13 dithered), each with
the rooms that use it (click: the next of them); *Sprites* – the world's 64
sprites as it starts, each in the colour of the first object that shows it
then (white if none), so wires and pins don't change colour there (click:
select the objects that show it, one after the other); *Sounds* – the world's sound table (Sound.md),
each with its name in the map, parameters and length, ▶ plays it as the game
does (also when muted); *Texts*, *Objects* (those in a room), *Robots* (the
levels: click the body, *Inside* for the interior) and *Wires* (hot or off) –
click one to go to its room and select it. Texts, objects, robots and wires
show the world as the loop last drew the selected room. The map leaves out links to and from the
robots' interiors ($09‑$0B, $0D in the levels: the player gets in and out by
the robot) and $3F (nowhere: Level 4's edges lead there, and its code takes
$3F for no exit). The links never change while a world runs; the walls do
(SET_WALL $B3AA: doors, the Lab's paintbrush, Level 5 opens the top of the start room), so an
edge walled up from end to end keeps its exit (Level 2's $3A↓$3D). The links
don't always form a plane (the sewer mazes lead back into themselves, Level 2's
subway wraps around, some exits are one‑way), so the map is
the layout found to show the most exits as rooms next door (a two‑way exit
counts twice): the rooms are placed best first, each where it shows the most
exits to the rooms placed so far, then moved, alone or with the rooms they
show exits to, by simulated annealing with a fixed seed (the same map every
time, 3–70 ms per world). An exit that doesn't lead to the room next door is
a yellow badge on that edge (click it to go there). Rooms shown next to each
other form an island, the player's first; rooms without exits (robot
interiors, chip and code rooms) follow as in the grid.
`Data/ro_map.sh` prints every world's map as text, with how many exits it
shows (v1.1: Level 1 64 of 72, Level 2 136/170, Level 3 87/118, Level 4
174/192, Level 5 76/93; before leaving out the robots' interiors and $3F,
growing breadth first from the player's room showed 60, 132, 80, 155, 70). The map keeps
the selected room in view while it is what the panel shows (its middle), so
when playing it follows the player; scrolled to the other sections, the panel
stays there. Arrow keys
follow exits. Hover shows object coordinates and the sprite or wire under
the pointer. Option‑ or Control‑click a sprite or a wire to select it in the
sidebar's *Current Room* lists (the canvas outlines it in yellow; a
press of ⌘ alone gives the game the mouse, Frontends.md "Input"). The
panel shows the room's properties (the floor and wall colours with their
tiles, the first object with its sprite, the last sound the game played),
the game, then the room's contents as the loop last drew the room: the
world's state where the draw phase of the page on screen started
(`GameLoop.memory`), so objects the code moves or turns into other sprites
(Level 1's room $0E rewrites sprites $29 and $2C into a robot in its first
tick) show as they are drawn, and wires as hot (orange, colour 5: the only
colour the gates and thrusters take for on) or off. *Objects in
the room*, *Carried objects*, *Other sprites drawn*, *Wires* and *Texts* are
lines of the sidebar's *Current Room*, their lists shown below the canvas.
While *Other sprites drawn* is shown there the draw phase runs once more each tick, as 6502 code
only, and every DRAW_SPRITE is recorded with the routine of the main loop
that drew it (`GameLoop.sprites`): objects (DRAW_ROOM_OBJECTS), robots
(DRAW_ROBOTS, DRAW_ROBOT_INTERIOR) and the world's own code (by address);
the texts' letters are left out. That takes about 1 ms per tick (10 ms in a
Debug build); then hover and click work on every sprite, otherwise on the
objects. Code rooms, which the loop doesn't draw, list the world as it starts.

The world's main loop runs on the emulator (with the
native routines) as in the game: each tick takes the CPU cycles it takes at
1.0205 MHz, so every room runs at its original speed, and the canvas shows
the hi‑res page on screen. The selected room is drawn by the world's draw
phase in place of the player's room, while the rest of the tick runs as in the
game; on a room change the room appears at once, drawn from the state at the
start of the tick. The loop runs frame by frame of the display (up to
60 Hz, `DisplayFrames`): as the clock reaches a tick, the whole tick runs at
once and its page is on screen right away; the next tick waits until the
clock has caught up, so the ticks keep their pace (`GameLoop.run`,
Engine.md). A key typed waits at most a tick, rather than up to two on the
Apple. The toolbar and the Machine menu have *Pause/Run* (also the space bar), *Step*
(one tick, when paused) and *Restart*; the sidebar's *Game* section shows
the tick and ticks/s, how the room is drawn and, folded, the native routines
in use with their entry points (and any routine the loader found modified,
which runs as 6502 code), each with a switch; marked among them, the
routines whose drawing the Mac draws over the page as the rest of the code
drew it – the texts and sprites (Frontends.md "The native
layer"; the thumbnails and the map show the page as the game drew it). The room thumbnails show the rooms after the world's
start‑up code; the selected room is shown live, and a room keeps its last
live frame once you leave it, so the map shows the rooms as last seen. A room
the player walks out of while playing is drawn again a tick later, without
the player.
The thumbnails and the map are made off the main thread when the world or the
display mode changes (`ViewerModel.prepareRooms`; in a Debug
build the 6502 takes 1–2 s to draw all rooms and the map up to 1 s), with a
progress indicator in their place meanwhile. For that the engine, symbol,
rendering and model types are `nonisolated` (the app target's default
isolation is the main actor); the viewer stays on the main actor.

*Play* sends the keyboard to the game and makes the view follow the player.
Keys are typed on the Apple's keyboard as they are (letters, digits, Ctrl,
Return, Esc, Tab; Delete is ←), so I J K M move, Ctrl‑I J K M move slowly,
space picks up and drops, `?` gives hints and Esc asks to quit. The arrow keys
move like I J K M, and with Shift slowly, as in the PC version (the Apple's
own arrow keys send codes the game takes for other keys). A movement key
held down repeats as on the //e (after half a second, then faster than the
ticks), so the player walks on until it is let go. A game controller
(Apple2Kit's `GameControllers`) is the
Apple's joystick with *Play*: the left stick or the d‑pad moves, A or X is
button 0, B or Y button 1 (either picks up and drops). The game moves the
player by how far the stick is pushed (Engine.md "Input"): a little, 1 step
a tick as with Ctrl; further, 2 then 4 across; all the way (and the d‑pad),
7 across and 15 up or down. A corner moves fully both ways, as the Apple
joystick's square gate does. The keyboard keeps working: a key switches the
game to the keyboard, moving the stick back to the joystick. The
sidebar's *Game* section names the controller. When a world hands
back to the loader (the menu, the next level, saving) the loader runs
(Loader.md): the canvas shows its screens, the keys go to it (the menu:
space or the arrow keys to choose, Return to load; the saving prompts; the
arrow keys are the Apple's there), and when it starts a
world the sidebar selects that world and the game goes on there; the
sidebar's *Game* ▸ *Drive* shows the disk in the drive and can insert another.
*Play* is in the game's world only, marked in the sidebar: the game starts in
Level 1 (with no game yet, in a world the menu starts: Level 1, a tutorial,
the lab) and reaches other worlds only through the loader – the next level,
the menu, a saved game restored. Levels 2‑5 as the disk has them and the
saved games in the sidebar are not the game (Level 3 starts in a wall, the
robots missing): choosing one, or any other world, turns *Play* off and only
shows it, running from its start‑up state, while the game waits as it was
left (`ViewerModel.gameLoop`); choosing the game's world again goes on with
it, *Play* back on if it was. *Restart* in the game's world starts a new
game where it started (Machine ▸ New Game…), after asking: what was played
since the last save is lost; in another world it starts that world again
from its start‑up state, without asking. File ▸ Show Storage Disks in
Finder (and a saved game's line in the sidebar, right‑click) shows the
folder the game's storage disks are kept in (`StorageDisks`), save.dsk
selected once the game has written it. *Step*
stops inside a tick that waits for a key. *Sound* plays the game's sounds
(the game stops while one plays, as on the Apple; Ctrl‑S is the game's own
switch), and the status shows the last one. Code rooms, and rooms the
world's code fails to draw, are drawn by the engine's room routines alone
(tiles, texts, objects) as 6502 code (`GameScreen.drawRoomOnly`).

The Mac app has one window (`RobotOdyssey.swift`, closing it quits) and the
menus of Apple2Emu (`GameCommands`): File – Open Disk Images… (⌘O), Close
All Disks; View – Display, Game ▸ Tile Grid, Empty Rooms,
Zoom ▸ Fit, 1×–5× (1×–5× is 280x192 points times that; Fit as large as the space allows, its width or its height; choosing 1×–5× sizes the
window so the room fills its space exactly, the panels shown keeping their
size, or, when the screen has no room for that, fills the screen and
switches to Fit; resizing the window by hand, or a panel leaving the room
less space than the zoom needs, switches to Fit too; only a zoom chosen
or a resize by hand is kept, with Fit also the room's size then, and at
launch, the game alone, the window is sized for it, not as it was with the
panels: `WindowSizer`, `ViewerModel.keptRoom`), then the panels Sidebar and Details (⌘1–2); Machine – Play (⇧⌘P),
Pause/Run (⌘P), Step Tick (⌘T), Restart World or, in the game's world, New Game (⌘R), Sound ▸ Enable Sound
and Volume (a slider, `VolumeMenuItem`, as Apple2Emu's; the volume kept, half
by default as Apple2Kit's), and giving the game the mouse (as ⌘ alone does).
The toolbar keeps the disks, Play, Pause, Step, Restart and the panels. It starts in Play without the panels
(they are not kept between launches).

In Debug builds `-openDisks <path>…` opens disks at launch (needs
`ENABLE_APP_SANDBOX=NO`).

The extracted data, the Python tools and the app read **your own disk
images**; nothing from the game is part of the app. `Data/Extracted` is game
data – keep it out of public repositories.

## The Apple TV app

A second target, `RobotOdysseyTV` (its own scheme, bundle id
`com.innersoft.RobotOdysseyTV`, tvOS only; the `RobotOdyssey` target is macOS
only). It compiles the `RobotOdyssey/` folder – engine, model, natives,
symbols, `ViewerModel`, `RoomCanvas`, the asset catalog and the bundled disks
– without the Mac's panels (`RobotOdyssey.swift`, `ContentView.swift`,
`WorldView`, `WorldPanel`, `CurrentRoomPanel` (the `Sidebar`): the target's
membership exceptions in the project; `RoomCell` and `WorldMapView` are shared), plus
`RobotOdysseyTV/`: the game full screen from launch (`TVGameView`), the
world played last (else the first), following the player and the loader.
Menu opens the menu over it (`TVMenu`, the game paused while it is open):
back to the game, Levels (the worlds and the saved games), Inspect Rooms
(the world's map, `WorldMapScreen`: `WorldMapView` full screen at full
thumbnail size, the rooms focusable buttons, the exit badges labels; a
room chosen is inspected, Menu closes it back to the game), Restart, the game's
keys Esc, ? and Ctrl-S, the display. Inspecting (`playing` off, as the
Mac's canvas out of Play, only from the map): the arrows go to the room next door, select or Menu
back to the map. `MouseCapture` does nothing there (no pointer), the native
layer's font is a `UIFont` (`PlatformFont`).

Input: a game controller is the Apple's joystick (Apple2Kit's
`GameControllers`, as on the Mac), a hardware keyboard the Apple's keyboard
(`AppleKeyboard`). The Siri Remote is read as a game controller's micro
gamepad (`SiriRemote`, absolute clickpad positions): a click on the
clickpad's edge is an arrow key held as long as the click (I J K M; the
loader: the Apple's arrow keys), a click in its middle space (take or
drop; the loader: Return); a finger moving on it is the Apple's mouse
(`ViewerModel.dragMouse`, the whole clickpad across = half the canvas's width),
so the player moves smoothly, into a robot. Play/pause takes the next tool
by the key of TOOL_KEYS after TOOL_MODE's tool (`ViewerModel.nextToolKey`;
TAKE_TOOL swaps one tool for another at once, the key of the tool in hand
does nothing): v1.1 cursor, soldering pen, remote control; v2.0 only the
cursor and the pen, its R switches the remote control on or off at once.
Play/pause held ½ s types R. In the loader play/pause pauses. Menu the
menu. A game controller's shoulders take the tools (left C, right
S, a trigger R), its ☰ the menu; the presses the system makes of its other
buttons (select, arrows, B as Menu) are left out, the joystick has them.

## The iPhone and iPad app

A third target, `RobotOdysseyTouch` (bundle id `com.innersoft.RobotOdysseyTouch`,
iPhone and iPad), built as the Apple TV app: the `RobotOdyssey/` folder without
the Mac's panels and menus (the same membership exceptions, `GameCommands`
too), plus `RobotOdysseyTouch/`: the game full screen from launch
(`TouchGameView`), the world played last, the status bar and home indicator
hidden. Buttons at the top right: the menu (`TouchMenu`, over the game at the
side, the game paused under it – the TV menu's entries, the display, Touch
Mouse, Open Disk Images…; Inspect Rooms closes it and opens the map full
screen, pinch to zoom (kept), a room tapped is inspected, an exit badge scrolls to its room, Close back to the game), the next tool, and the on‑screen keyboard (a
hidden text field whose typing goes to the game, Return included; the game moves up and scales to fit the space above it).

Touch: *Touch Mouse* (on by default, kept) makes the screen the Apple's
mouse, as the Mac's taken mouse: a drag moves the player
(`ViewerModel.dragMouse`, the card put in at the first drag), a tap is the
button (`clickMouse`; before the card is in, the first tap is space). Off, a
swipe types one I J K M, a tap space. In the loader a swipe is an arrow key
and a tap Return; inspecting, a swipe goes to the room next door and a tap
back to the map. A hardware keyboard and a game controller work as on the
Mac.

Not there yet: a tvOS app icon and top shelf image (the asset catalog has
the Mac's only), opening other disk images (only those in the bundle), and
storage that lasts – tvOS may purge the app's Application Support folder,
where `StorageDisks` keeps the games saved.
