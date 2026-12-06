# Robot Odyssey I (Apple II) – Symbols

Every address the Swift code knows is in one place, the symbol maps in
`RobotOdyssey/Symbols`: each variable, table, sprite and routine by name,
with its address in every engine build and version, and for each routine a
native replaces, the fingerprint of its code. The native routines use the
names, the loader checks the fingerprints when it loads a world, and the
Mariani `.sym` files are written from the same maps (`Data/ro_symbols.sh`).

What a symbol map is made of is Apple2Kit's, for other games too
(`Sources/Apple2Kit/Natives`, its Docs/Natives.md): the kinds of symbol, a
routine's fingerprint (`Code`), the names, memory by name (`RAM`) and the
`.sym` writer (`SymbolFile`). A symbol there has one address; a program in
several builds has a map for each, classes with a common parent. The maps
and the natives are here.

## How the code is shared

| Part | Where | Shared by |
|---|---|---|
| engine main | $9500‑$B7D6 (drawing, text, object motion, input) | every world, v1.0 and v1.1: one file, byte for byte |
| engine build *levels* | $1A50, $B8E0, $D000, $F000 (side A) | Levels 1‑5 and their saved games |
| engine build *kit* | $B900, $D000, $F000 (side B; its robot state in the $14C0 code) | Robot Anatomy, Toolkit |
| engine build *lab* | $B8E0, $D000, $F000 (side B; robot state in the $0B00 code) | Innovation Lab and its tutorial |
| world code | $0803, $8EF0 (levels), $0B00/$14C0 (side B) | one world each |
| loader | $4000‑$5DFF (tracks 0‑1) | everything; the same addresses in v1.0 and v1.1 |

The three engine builds are the same code assembled with their variables,
tables and sprites in other places (the robot drawing at $D2BC in the
levels, $D2AB in the kit and the lab, its variables at $8Exx, $1Bxx and
$13xx). Each engine file is assembled for one load address, so a code
address names the same instruction in every world of a build.

Between v1.0 and v1.1 **only the language card's $D000 bank** changed: engine
main, $1A50, $B8E0/$B900 and $F000 are identical. In the levels' $D000 bank
v1.0 has a few bytes more, so everything from DRAW_INTERIOR_PARTS on is 1‑4
bytes later (DRAW_INTERIOR_PARTS $D7D1, ROBOTS_THRUSTERS $D834, ENG_DA44
$DA46, ENG_DA90 $DA93, ROBOTS4_UPDATE $DE11, CRYSTALS $DE96, CRYSTALS2
$DF82, PLAYER_WALK_SPRITE $DFA4; DRAW_ROBOTS and PLAYER_IN_ROBOT stay).
Level 1's v1.0 code calls exactly these addresses; otherwise it is v1.1's
(the same addresses, `Level1Symbols`). The kit's and the lab's $D000 banks
move from $DA1E and $D9B7 on (PLAYER_IN_ROBOT $DC11 and $DBA7 in v1.0), after
their robot drawing. The loader keeps its addresses; its file table differs
in eight lengths (DiskLayout.md).

None of the worlds' start‑up code changes engine code (it sets MOVE_KEYS,
FLAG_9C51, DRAW_VECTOR and the vector at $A66D), so the engine code can be
checked as it comes from the disk.

## The maps

The game's are split the way its code is shared: a parent for what every
world has at the same place, a class an engine for the rest. A world's
engine and the disks' version make its `Variant`, and `Variant.symbols` is
its map – the engine's class, made for the version.

* `GameSymbols` – the parent: the zero page, the world image
  ($6000‑$94FF) and engine main, 256 symbols, the same in every world and
  version. `GameSymbols.address(\.drawSprite)` and `mem[\.currentRoom]` need
  no world.
* `LevelsSymbols`, `KitSymbols`, `LabSymbols` – the three engines (135, 84
  and 91 symbols): their pieces at $B8E0/$B900, $D000 and $F000, the robots'
  state and the drawing's variables, tables and sprites, which the levels
  keep in the world image and the kit and the lab in the world's code. Each
  file is in the levels' order, so the three read side by side.
* `EngineSymbols` – a protocol with the 69 names every engine has, each at
  places of its own (`robotX` is $8EBF in the levels, $1BCF in the kit,
  $1390 in the lab): the robots, their circuits and drawing, the wires.
  Code that runs in every engine is written for it; the compiler checks
  that each engine's class has them all. `ToolSymbols` adds the 15 of the
  player's tools (the soldering pen and the pins, carrying, PLAYER_IN_ROBOT)
  that the three engines of the game have and the Preview's hasn't.
* `LoaderSymbols` – the loader (RobotOdysseyLoader.sym): boot stage 2, the
  loader's requests, saving and restoring, its prompts and the addresses of
  the app's loader natives (Loader.md); and how its file table tells the
  version.
* `Levels20Symbols`, `Kit20Symbols`, `Lab20Symbols` – v2.0's engines (the
  kit's: the training worlds of side C; the lab's: the Lab and Chip Design),
  the v1.1 classes with each address carried over by `Data/ro_port20.py`:
  it aligns v1.1's engine pieces with v2.0's byte for byte and takes each
  symbol's new address from the operands that referred to it (or its own
  byte). Engine main is v1.1's byte for byte; the levels' world variables
  are 4 bytes lower. Generated, with v2.0's code fingerprints: regenerate
  rather than edit (`ro_port20.py … levels --swift > Levels20Symbols.swift`),
  but for the hand-written end from `// MARK: v2.0's own`, which
  regenerating keeps: what has been looked at in v2.0 first (the chips: the
  levels' and the lab's interpreter, its stack, the page table `CHIP_PAGES`,
  the lab's burner variables). With it the two are `ChipSymbols`, which the
  chip view needs (Engine.md, *Chips*).
* `Preview20Symbols` – Robotropolis Preview's engine (v2.0, side B;
  RobotOdysseyPreview_v2.0.sym): `Kit20Symbols`' names carried over by
  `ro_port20.py … preview`, which finds the kit's code where the Preview's
  pieces moved it (instructions compared with their addresses left out,
  the longest runs first, then the operands vote); the tools' names it
  leaves out, so the class is an `EngineSymbols` only. Generated, but for
  its hand-written end (`// MARK: the Preview's own`: the world's tick, the
  demo engine, the message windows), which regenerating keeps
  (DiskLayout.md, *Robotropolis Preview*).
* `Loader20Symbols` – v2.0's boot, block loader and menu (Loader.md,
  *Version 2.0*; RobotOdysseyLoader_v2.0.sym).
* `Level1Symbols` – Level 1's own code, for the debugger (`L1_` names).
* `InnovationLab20Symbols` – v2.0's Innovation Lab's own code: the burner
  (its tick, the burn button, the conditions, the burn's steps, the
  flash) and its tables (`IL_` names in RobotOdysseyLab_v2.0.sym); what the
  natives BURN_BUTTON (reverse burning) and BURN_FLASH and the wipe check and call (Engine.md, *Reverse
  burning*), with the toolbox's return in `Lab20Symbols`.
* `GameSounds` – the sounds the worlds play, by name, each with its
  parameters (tone or noise, length, sweep, pitch; several pitches where the
  code computes it): what the native PLAY_SOUNDS names what it played by
  (Sound.md). Data/ro_sounds.sh checks every world's sound table against it.

A symbol is a `Byte`, a `Word` (low byte first), a `Table` (bytes indexed
from the address), a `Routine` (Apple2Kit's kinds) or a `Sprite` (16 rows,
the game's own), with its address:

```swift
let moveDX = Byte(0x9C22)               // GameSymbols: every world, every version
let robotX = Byte(0x8EBF)               // LevelsSymbols; KitSymbols has Byte(0x1BCF), LabSymbols Byte(0x1390)
let pulsePhase = Byte(0x8E9E)           // LevelsSymbols: the levels only
```

The ten routines that moved in v1.0 (eight in the levels, PLAYER_IN_ROBOT
in the kit and the lab) and the two whose code differs get their value in
the class's initialiser, from the version:

```swift
let drawInteriorParts: Routine
init(_ version: Version) {
    drawInteriorParts = Routine(version == .v1_0 ? 0xD7D1 : 0xD7D0)
```

The name of a symbol is its property's: `moveDX` is MOVE_DX in the `.sym`
files, `drawRobot2Scan` DRAW_ROBOT2_SCAN, `engDA44` ENG_DA44 (a trailing
address); a `guess` adds `_Q`. One name for Swift and the debugger. Each
`.sym` file is one map's symbols, its parent's included
(`Variant.symbols.named`).

## Native code by name

The native routines are methods of `Engine` (the machine as a native sees
it: memory `m`, registers `r`, the input devices). `m` is Apple2Kit's `RAM`
by the map of the world's engine, the CPU's own memory with every symbol of
the map as a property:

```swift
m.robotX = m.objX[body]           // a Byte is a UInt8, a Table indexes from its address
m.drawX = m.robotX &+ 3
m.spritePointer = m.blankSprite   // a Word is an Int, a Sprite its address
drawSprite(colour: 4)
```

`Engine` is written for any engine's map (`Engine<Map>`), and each native
for the symbols it needs: engine main's routines for what every world has
(`extension Engine`), the robot drawing for the names the engines share
(`extension Engine where Map: EngineSymbols`), the levels' own routines for
`LevelsSymbols`. The compiler makes a version of each for the engines that
run it, the addresses folded in; `Natives<Map>` lists them for an engine
and `Native.all(variant)` has the list of each.

Routines that take a variable as a parameter pass its symbol
(`limit(\.moveDX, to: \.limitX)`, then `m[move]`). Code that looks at a
memory image (the model, the viewer, the checks) reads the symbols every
world has straight from the array, `mem[\.currentRoom]`,
`mem[\.objRoom, o]`, and an engine's own through its map:
`world.engine.symbols.wireTo.address`.

`m.robotX` compiles to a load of the address from the engine's map and a
byte access: `RAM`'s accessors are the kit's, `@inlinable`, so the
compiler folds the key path into the native's own code, which needs an
optimised build (Release; the scripts in Data build with `-O -wmo`). One
pitfall: in code for any engine's map (`Engine<Map>`) the compiler now and
then leaves a key path to be made at every call – it did for
VERTICAL_LINE_END, written by its address now. A symbol passed from one
native to another goes as its address (`limit(m.address(\.moveDX), …)`),
not as a key path. Measured 2026‑11‑14 (v1.1, three robots in the room):
the native DRAW_ROBOTS takes 2.9 µs a call, 12.8 µs while the canvas's
layers are kept (11.1 µs and 20.1 µs with the app's own single map
before); a tick of Level 1 1.55 ms of the Mac's time (1.94 ms). In Debug
builds the natives go through the key path at every access, many times
slower.

## The loader's check

1. **Version.** `LoaderSymbols.version(of:)` hashes the file table's entries
   ($4D5E‑$4EE9) from track 1: one MD5 for every known v1.0 dump, another
   for both v1.1 sides. The cracks patch the loader's code, not its table.
2. **Variant.** `WorldBuilder` loads a world with its engine
   (`WorldDefinition.engine`; a saved game takes the matching level's), so it
   knows the variant, and with it the world's map.
3. **Fingerprints.** It checks every routine the natives need right after
   loading (`CodeCheck`): the MD5 of the routine's code ranges (variables
   inside left out) must be the variant's. `CodeCheck.natives` are the natives
   whose routines all match; `CodeCheck.differing` names the others.
4. **Install.** `GameScreen` installs exactly `CodeCheck.natives`. A routine
   whose code differs – a modified or damaged disk – runs as the original
   6502 code, and the natives that need it too; the viewer lists it under
   *Notes*. An unknown version gets no natives: the whole engine runs as 6502
   code, which works with any version the loader can load.

Tested with a copy of v1.1's side A where DRAW_ROBOTS draws the scanning
robot's bar in another colour: the five levels report DRAW_ROBOTS as
differing and run it as 6502 code, every other native still runs, and the
frames and ticks are identical with and without natives.

## Natives

> **Since 2026‑11‑25:** `Native` is the four natives that say where their code draws (DRAW_TEXT, big text too, DRAW_SPRITE, DRAW_ROBOTS, DRAW_ROBOT_INTERIOR: a name, the routine and its `drawing`), checked by their own routine's fingerprint alone (no `uses`); `Engine`, `Natives<Map>`, `Native.Flags` and the Swift ports are removed, and so is `native_check`. The maps keep every symbol. What follows describes the earlier natives.

`Natives.all` (Natives/Natives.swift; the ports beside it in RobotOdyssey/Natives)
lists each native of an engine: the routine it takes over, the routines it reproduces
besides (`uses` – what it calls or falls into, e.g. READ_INPUT uses the
object motion), what it is (`Native.Flags`), the method to run (`run`) and,
for one that draws on layer 3, what it draws (`drawing`). The flags:
`leavesRegisters`, callers use the registers it leaves (compared by
native_check); `drawsOnLayer3`, its drawing goes on the native layer
(Frontends.md "The native layer"). The texts, sprites, plots and lines
(DRAW_TEXT, DRAW_BIG_TEXT, DRAW_SPRITE, PLOT, HORIZONTAL_LINE,
VERTICAL_LINE) are natives with no `run`: the original code runs, and the
machine follows its drawing onto layer 3. A native may report the cycles the
original takes (`Engine.elapsed`; PLAY_SOUNDS does) and the sounds it
played (`Engine.sounds`). Each routine of a native that runs has its code
ranges and MD5 in the symbol maps; one that only draws on layer 3 needs the
fingerprints its routine has (DRAW_TEXT and DRAW_BIG_TEXT change their own
code and have none). The viewer lists them all in one list, a switch each,
those on layer 3 marked.

## Mapping a new routine

1. Name its variables, tables and entry: in GameSymbols if every world has
   them at the same place (engine main), else in each engine's class under
   the same name, and in `EngineSymbols` if code for every engine is to use
   them (`ToolSymbols` if the Preview hasn't it).
2. Give the routine its code: the ranges from its entry up to the next
   routine, without the variables between, with `md5: ""`:
   `Routine(0x9C53, code: 0x9C53 ..< 0x9C88, md5: "")`, in each engine's
   class with that engine's ranges.
3. `Data/ro_symbols.sh --code` on the v1.0 and v1.1 disks prints its MD5 in
   every variant (and whether all worlds agree); copy them in. Where the
   versions differ, the routine gets its value in the initialiser.
4. Port it as a method of `Engine` (for the maps that have its symbols), add
   it to `Natives.all` with what it uses, and run `Data/native_check.sh` on
   both versions.
5. `Data/ro_symbols.sh` rewrites the `.sym` files.

## Symbol files

`Data/ro_symbols.sh` writes them in the AppleWin/Mariani format (`ADDR NAME`,
CRLF; lines starting with `;` are comments):

| File | Names for |
|---|---|
| `RobotOdyssey.sym` | Levels 1‑5 and their saved games, v1.1. The `L1_` names fit Level 1's code only: levels 2‑5 have other code at $0800‑$1FFF and $8EF0 |
| `RobotOdyssey_v1.0.sym` | the same for v1.0 |
| `RobotOdysseyKit.sym` | Robot Anatomy, Toolkit (v1.1; v1.0's differ only where no symbol is yet) |
| `RobotOdysseyLab.sym` | the Innovation Lab and its tutorial (likewise) |
| `RobotOdysseyLoader.sym` | boot stage 2, the loader, the menu, saving and restoring ($4000‑$5DFF). During play that area is hi‑res page 2, so keep these names off there |
| `RobotOdyssey_v2.0.sym`, `RobotOdysseyKit_v2.0.sym`, `RobotOdysseyLab_v2.0.sym` | v2.0's levels, training worlds, Lab and Chip Design (no `L1_` names: v2.0's Level 1 code is another) |
| `RobotOdysseyLoader_v2.0.sym` | v2.0's boot, loader and menu |

### In Mariani

Mariani (1.5) has AppleWin's debugger: *Window → Show Debugger* (F7). Its
*Debugger Command Line* takes AppleWin's commands, and the console shows
their output. How it finds symbol files (Mariani's source,
[sh95014/AppleWin](https://github.com/sh95014/AppleWin): `CmdSymbolsLoad`,
`DebugInitialize`, `source/frontends/mariani`):

* Its program folder is `~/Library/Application Support/<bundle id>/`. For
  the installed Mariani that is `com.applewin.marianipro`
  (`CFBundleIdentifier` in the app's Info.plist).
* `SYMUSER LOAD "name"` reads *name* in that folder. The name is appended to
  the folder's path, so an absolute path doesn't work (`RUN` takes one,
  `SYM… LOAD` doesn't).
* When the emulator starts, it loads `A2_USER1.SYM` from that folder into
  the User 1 table, next to its own `APPLE2E.SYM` (ROM, I/O, zero page) and
  `A2_BASIC.SYM` (Applesoft), and runs `DebuggerAutoRun.txt` from there once.

**Setting up:** run `Data/ro_mariani.sh` once (with the app's path if it
isn't in /Applications or ~/Applications), then restart Mariani. It finds
the program folder from the app's bundle id and puts there:

* links to the five `.sym` files, so Mariani always reads what
  `ro_symbols.sh` last wrote;
* `A2_USER1.SYM`, a link to `RobotOdyssey.sym`: the levels' names load by
  themselves;
* a `DebuggerAutoRun.txt` with the loader's names in the second user table,
  off until needed, and Applesoft's names off:

  ```
  SYMUSER2 LOAD "RobotOdysseyLoader.sym"
  SYMUSER2 OFF
  SYMBASIC OFF
  ```

It leaves an `A2_USER1.SYM` that isn't a link and an existing
`DebuggerAutoRun.txt` alone.

**Commands** (the debugger takes a name wherever it takes an address):

| Command | |
|---|---|
| `SYMUSER CLEAR`, then `SYMUSER LOAD "RobotOdysseyKit.sym"` | another world's names, or the levels' again after `ro_symbols.sh`. LOAD adds to a table: without CLEAR, names dropped since stay and every name already there is listed as a duplicate |
| `SYMUSER2 LOAD "RobotOdysseyLoader.sym"` | the loader's names in a second table |
| `SYMUSER2 ON` / `SYMUSER2 OFF` | show them in the loader, hide them during play |
| `SYMBASIC OFF` | hides Applesoft's names. They cover $D000‑$F7FF, where the game runs its language‑card code, and would name addresses our files don't |
| `SYM L1_SHUFFLE_OBJECTS` | look up a name (or an address) |
| `BPX L1_MAIN_LOOP` | breakpoint: one stop per tick |
| `BPMW L1_SHUFFLED`, `BPM CURRENT_ROOM` | stop when a variable is written, or read or written |

Notes:

* The user tables are searched before the ROM's and Applesoft's (AppleWin
  looks from the last table to the first), so where two tables name an
  address, ours wins. A table turned OFF names nothing in the disassembly.
  `APPLE2E.SYM`'s monitor names ($F800‑$FFFF) still label the engine's
  code there wherever our files have no name; its I/O names ($C0xx) are
  worth keeping.
* Loading prints a line for each of our names on an address another table
  names (`Info.: … aliases …`), and a warning for names longer than 20
  characters (23 in `RobotOdyssey.sym`, e.g. SHIFTED_SPRITE_ROUTINES). Both
  are only notes: the names load.
* *Go to Symbol* (top of the window) lists the names of every table, ON or
  OFF. It copies them the first time the window opens: names loaded later
  show in the disassembly at once, but in that list only after Mariani
  restarts. Hence the `A2_USER1.SYM` link.
