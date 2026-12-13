# Data – tools and extracted data

Python 3 scripts, no dependencies. Run them from this folder.

```sh
A="path/to/diskA-1.1.dsk"   # the current images: v1.1, 4am crack, side A
B="path/to/diskB-1.1.dsk"   # side B
STATE="path/to/ROv1.1_L1_SaveState.yaml"  # Mariani/AppleWin save state in Level 1 (from diskA)

python3 ro_extract.py "$A" "$B" Extracted/v1.1 [--rooms]   # all worlds -> bin/json/png
python3 ro_verify.py "$STATE"        # renderer vs. the original drawing code: 64/64 rooms identical
python3 ro_timing.py "$STATE" 20     # cycles per tick of the Level 1 main loop
./ro_symbols.sh                      # writes the .sym files from the app's symbol maps
./ro_symbols.sh --code "$A" "$B"     # each mapped routine's fingerprint in every world
./ro_mariani.sh                      # once: the .sym files into Mariani's debugger
python3 ro_chips.py "$A" "$B"        # disassemble the chips (also: STATE.yaml or a STORAGE.dsk)
./ro_sounds.sh [--wav DIR] "$A" "$B"   # the worlds' sound tables, every sound by the original code (WAVs)
./ro_map.sh "$A" "$B"                # every world's map (WorldMap) as text: exits shown, islands, badges
./loader_check.sh [--png DIR] "$A" "$B"   # the loader on the emulator: next levels, menu, intro, game sounds, menu natives, save, restore, new storage disk
./mouse_check.sh "$A" "$B"            # the mouse card (AppleMouse): plugging in and out, walking at the game's pace, keys, clicks, soldering, carrying
./room_bench.sh "$A" "$B" frames=1200  # CPU per display frame in a room (Release): run, in-between frames, images
./ro_dump.sh DIR "$A" "$B"            # every world's memory as its main loop starts, to disassemble
python3 ro_title.py "$A" Extracted/v1.1 [--verify]   # title screens -> title_N.png/.bin
python3 ro_icon.py "$STATE" ../RobotOdyssey/Assets.xcassets/AppIcon.appiconset   # app icon
python3 ro_tv_icon.py "$STATE" "$A" "../RobotOdysseyTV/Assets.xcassets/App Icon & Top Shelf Image.brandassets"   # tvOS icon + Top Shelf
python3 ro_shuffle.py "$A" "$B" ../Docs/crystal_spots.png   # Level 1: the black crystal's six spots
# v2.0 (three sides, the woz-a-day .woz images; the Swift tools and the app open them as they are)
W="../RobotOdyssey/Resources"                       # diskA.woz diskB.woz diskC.woz
python3 ro_files20.py $W/diskA.woz                   # the loader's file table and load scripts
./ro_boot.sh $W/diskA.woz /tmp/v20 100 41:ret 50:ret 99:dump:level1   # boot on the real Disk II, dumps
python3 ro_port20.py "$A" "$B" $W/diskA.woz $W/diskB.woz $W/diskC.woz levels --swift > ../RobotOdyssey/Symbols/Levels20Symbols.swift
python3 ro_port20.py "$A" "$B" $W/diskA.woz $W/diskB.woz $W/diskC.woz preview --swift > /tmp/P.swift && mv /tmp/P.swift ../RobotOdyssey/Symbols/Preview20Symbols.swift   # keeps its hand-written end
./loader_check20.sh $W/diskA.woz $W/diskB.woz $W/diskC.woz
./reverse_burn_check.sh [--png DIR] $W/diskA.woz $W/diskB.woz $W/diskC.woz   # the lab's burner in reverse: chips rebuilt and burned back
```

## Scripts

| Script | Purpose |
|---|---|
| `ro_disk.py` | read .dsk images in the game's sector order (`Disk.read(page, count)`); a `.woz` is decoded first (`ro_woz.py`); v2.0's 512-byte ProDOS blocks: `Disk.block(n)`, `Disk.read_blocks(first, length)` |
| `ro_woz.py` | a `.woz` (WOZ 1/2) as a 140K DOS-order `.dsk`: every 16-sector track decoded from its bits (`ro_woz.py IN.woz OUT.dsk`); the v2.0 sides decode completely (the copy protection's timing is lost) |
| `ro_files20.py` | v2.0's loader from side A: every `LOAD_FILES` call with its file entries (block, address, length), the world scripts by index and the next-level scripts (`ro_files20.py diskA.woz`) |
| `ro_port20.py` | the v1.1 engine symbols carried over to v2.0: each engine piece of v1.1 aligned with v2.0's byte for byte, each symbol's new address from the operands that referred to it (or its byte); prints them, or with `--swift` the whole class (`Levels20Symbols`, `Kit20Symbols`, `Lab20Symbols`, with v2.0's code fingerprints, their hand-written end from `// MARK: v2.0's own` kept); `preview`: `Kit20Symbols` carried to Robotropolis Preview's engine, whose code moved piece by piece (the longest runs of equal instructions, addresses left out, wherever they lie), the tools' names left out, the class's hand-written end kept (`Preview20Symbols`) |
| `loader_check20.sh`, `loader_check20.swift` | v2.0's loader as the app runs it (`Loader.install20`, `WorldBuilder20`), headless on the three sides: every world built; levels 1‑4's exit code and the next level arriving and running; each of the menu's ten worlds started from Level 1's menu (Esc Esc, Space × n, RETURN); the save's prompts' letters on the texts' layer; Level 1 saved on a new storage disk and read back (`savedGames`), restored from the menu (O) and compared with `WorldBuilder20`'s, *C* making a new disk; `--png DIR` writes the screens, `--only SCENARIO` runs one (next, menu, texts, save, restore, new) |
| `reverse_burn_check.sh`, `reverse_burn_check.swift` | build the app's sources with a checker for reverse burning, the natives BURN_BUTTON and BURN_FLASH (v2.0's Innovation Lab, `WorldBuilder20`): test chips (gates, flip‑flops, Chip Design's chip 1, Level 1's chips 1 and 2 with nested chips) put in the burner's socket with an empty prototype; the burn button flashes the prototype's body (its colour followed tick by tick) and rebuilds the circuit after the last flash, the original burner burns it back into an empty chip, and the two programs must be the same circuit (compared as graphs); a case with every chip filled must abort with *CHIP TOO COMPLEX* and change nothing; the prototype's body must flash and be its colour again after (BURN_FLASH's native first compared with the original on a burn, tick by tick); the viewer's prototype (`ReverseBurn.burnPrototype`, the burner's compile on a copy) must be the burnt chip's program and pin directions, memory unchanged; Wipe of the burnt chip must leave it empty (length 11, pins unused), Wipe of the prototype must empty it, the toolbox's counts as before, and a reverse burn work again with a chip in the room; `--png DIR` writes the rebuilt prototypes (Engine.md, *Reverse burning*) |
| `ro_boot.sh`, `ro_boot.swift` | boot a program disk headless on Apple2Kit's Disk II (a `.woz` with its bits: the v2.0 copy check passes), with no ROMs: hooks for the boot ROM's $C600 and sector read $C65C and the monitor's PREAD (from the menu); keys and dumps (64K, language card, PNG) at times or where PC gets to; prints every JSR target with its count. For mapping a loader we don't know (`./ro_boot.sh DISK OUTDIR SECONDS [EVENT...]`, events in the script) |
| `ro_catalog.py` | file catalog of v1.0/v1.1: every world's segments, engine pieces, level exit entries |
| `ro_world.py` | build world memory images (incl. levels 2‑5 via the exit code on the emulator) and decode them |
| `ro_render.py` | draw a room exactly like the engine (hi‑res bytes) and convert to PNG |
| `ro_extract.py` | extract everything (see below) |
| `ro_verify.py` | run the original drawing routines on the emulator and compare with `ro_render` |
| `ro_timing.py` | run the main loop of a save state on the emulator and measure cycles per tick |
| `ro_symbols.sh`, `ro_symbols.swift` | build the app's symbol maps (`RobotOdyssey/Symbols`, Docs/Symbols.md) with a writer: the Mariani/AppleWin symbol files (Apple2Kit's `SymbolFile`), or with `--code` the MD5 of every mapped routine's code in every world on the given disks (to map a new routine) |
| `ro_mariani.sh` | run once: links the `.sym` files into Mariani's program folder (`RobotOdyssey.sym` also as `A2_USER1.SYM`, loaded at start‑up) and writes a `DebuggerAutoRun.txt` (Docs/Symbols.md, *Symbol files*) |
| `ro_chips.py` | find the chips (program disks: the loaders' set‑up; save state; storage disk: every saved game) and disassemble them (the app's `ChipParser` reads them the same way, with the same names, `.` for `_`; the app's listing describes them by their wiring instead, `ChipSlot.listing`) |
| `ro_chip_disasm.py` | Micah Dowty's chip disassembler (PC CHP/CSV files, same bytecode as the Apple II; MIT licence, ported to Python 3) |
| `ro_sounds.sh`, `ro_sounds.swift` | build the app's sources with a sound tool: every world's sound table by name against the sound map (`GameSounds`), every sound of the map run by the original PLAY_SOUNDS (cycles and speaker clicks), with `--wav DIR` as WAV files rendered like the app (`SpeakerRenderer`); Docs/Sound.md |
| `loader_check.sh`, `loader_check.swift` | build the app's sources with a checker that drives the original loader headless (`Loader`, `DiskDrive`, `GameLoop`) with keys: levels 1‑4's exit code and the next level arriving and running, Level 1 saved on a new storage disk (the slot read back must hold the world as it was), the menu and its five worlds (chosen with ↓), Esc in the menu (its tune, Robotropolis then without its intro), Robotropolis with PLAY_INTRO switched off (the intro plays, its tunes streamed 1/60 s at a time as the viewer does must equal each tune rendered at once), the menu natives (DRAW_PICTURE, XOR_BLOCK) call by call against the original in the menu, the title and the intro, Level 1's sounds run and streamed as the viewer does (noted by name, no pause the original doesn't have, no click where the player runs dry), the walls easter egg (Ctrl‑A Ctrl‑L T, then Ctrl‑E), the saved game restored from the menu (equal to `WorldBuilder`'s after one tick but for the loader's own bytes), a new storage disk made with *C*; `--png DIR` writes the screens on the way (Docs/Loader.md) |
| `ro_map.sh`, `ro_map.swift` | build the app's sources with a map printer: for every world on the disks the map of the *Map* view (`WorldMap`) as text, with the player's room in brackets, how many exits it shows as rooms next door, the time it took, and the exits left as badges; paths must be absolute (the script runs in `Data/`) |
| `mouse_check.sh`, `mouse_check.swift` | build the app's engine sources with a checker for the Mac's mouse as the game's (`AppleMouse`, the mouse card in slot 4), headless, in Level 1 and every kit and lab world: the card in where a tick starts (INPUT_DEVICE 2, SLOT_POINTER, its ROM, the game's own set-up with its CLAMPMOUSE), the mouse moved 3 right (the player 3), 30 right (7, the rest lost), 30 up (15), K typed with the card in (7 right), the card out (INPUT_DEVICE, SLOT_POINTER and the ROM page as before); the player put on a free pin (a room without a chip), the pen taken with S, a click (a wire started), walked by the mouse to a pin of the other type and a click (the wire made), pressed on a free pin for 3 ticks with the mouse wobbling (one press: the wire still being made), a click on a wired pin and one held for 4 ticks (the wire cut, no new one started); in Level 1 gate $25 taken with a click and moved 7 by the mouse (its wires with it) (Frontends.md "Input") |
| `room_bench.sh`, `room_bench.swift` | build the app's engine sources (-O) with a headless benchmark of what the viewer does each 1/60 s in a room: run the game loop to the clock, the in-between frame (smooth movement), `Screen.images` and the thumbnail when the page changed; thread CPU time of each part and the total as % of a core. Options: `frames=N` (600), `world=ID` (level1), `room=HEX` (2), `no-smooth`, `playing` (the player put in the room; else the loop observes it). `APPLE2KIT_PACKAGE=<copy>` builds against another kit working copy (A/B a kit change) |
| `wire_ends.sh`, `wire_ends.swift` | debug: a room's pin objects and the wires the page draws, with the way each end leaves its pin (`PinDirection`), in every world that has chip pins there (`wire_ends SIDE_A SIDE_B [room=HEX] [ticks=N]`) |
| `wire_carry.sh`, `wire_carry.swift` | debug: the player carries a chip one step with smooth movement: per display frame the chip's place, the wire ends on it, and the ways the in-between frame's wires leave the chip (`wire_carry SIDE_A SIDE_B [world=level1] [room=9] [chip=E8] [key=09] [frames=40]`) |
| `ro_dump.sh`, `ro_dump.swift` | build the app's world sources with a dumper: every world's memory as its main loop starts (after its start-up code, the language card pieces in), `DIR/<id>.main.bin` (64K, bank 2 at $D000) and `<id>.bank1.bin`, and as loaded (`<id>.start.bin`); the v2.0 sides too (with each world's natives), to disassemble with `dis6502.py` (Apple2Kit's `Data/`) (the kit's and the lab's pieces at $D000/$F000 aren't in `ro_world.py`'s images) |
| `cpu6502.py` | small NMOS 6502 emulator for the Python tools (documented opcodes, cycle counting); the app's CPU is the `MOS6502` package |
| `packages.sh` | sourced by the `.sh` scripts that build Swift: compiles the packages the app uses, `MOS6502` and Apple2Kit's core (its `Emulator` and `Natives` folders), into modules and sets `$PACKAGES` (swiftc flags). Sources: `$MOS6502_PACKAGE`/`$APPLE2KIT_PACKAGE`, else the working copies beside this project (`../../MOS6502`, `../../Apple2Kit`), else GitHub clones (`$MOS6502_REF`, default 1.0.0; `$APPLE2KIT_REF`, default main) |
| `apple2kit_data.py` | imported by the Python tools that use `dis6502.py`/`hires.py`: those live in Apple2Kit's `Data/` (with `hexdump.py`; `$APPLE2KIT_PACKAGE`, else `../../Apple2Kit`) |
| `aws_state.py` | extract main/aux RAM from a Mariani/AppleWin `.yaml` save state |
| `ro_title.py` | unpack the title pictures like the menu ($0A71) and write the three title screens; `--verify` compares with the original unpacker and wipe on the emulator (format: `Docs/DiskLayout.md`, *Title pictures*) |
| `ro_icon.py` | the app icon: robot 2, Scanner (the blue one), drawn by the engine ($9D18, $D2BC) from the save state, 20× on a dark background, all macOS sizes |
| `ro_tv_icon.py` | the tvOS brand assets: the app icon's robot on two parallax layers (Front: the pixel art; Back: background and glow), 400x240 @1x/@2x and App Store 1280x768; Top Shelf and Top Shelf Wide: the title screen (screen 2) 6× at @2x |
| `ro_shuffle.py` | Level 1's shuffled black crystal (L1_SHUFFLE_OBJECTS, Docs/Engine.md): its six maze spots drawn like the engine, the crystal in white, in one PNG (`Docs/crystal_spots.png`) |

## Extracted/v1.1

| File | Contents |
|---|---|
| `<world>.bin` | world image $6000‑$94FF (0x3500 bytes) |
| `<world>.code.bin` | $0800‑$1FFF: the world's own 6502 code |
| `<world>.json` | rooms (walls, links, colours, objects, texts; `code` for rooms holding 6502 code), all objects (with wires), all texts, robots |
| `<world>.png` | all 64 rooms; room *n* at column *n*%8, row *n*/8 |
| `<world>/room_NN.png` | single rooms (with `--rooms`) |
| `font.bin` | 8 glyph rows × 96 characters ($A0‑$FF), row 0 = bottom, bit 0 = left |
| `colors.bin` | 32 colours × 4 pattern bytes |
| `title_1..3.png`, `.bin` | the title screens: “The Learning Company presents”, the Robot Odyssey title, the menu frame (8K hi‑res page each) |
| `chips.txt` | disassembled chips of Level 1 and the Innovation Lab Tutorial (`ro_chips.py "$A" "$B" > …`) |

Worlds: `level1`‑`level5`, `anatomy` (Robot Anatomy), `toolkit`,
`labtutorial` (Innovation Lab Tutorial), `lab` (Innovation Lab).
Levels 2‑5 show the state when entered from an untouched previous level.

The `.bin` files are raw data from the game disks and are not committed
(`.gitignore`); `ro_extract.py` and `ro_title.py` write them.

## Mariani symbol files

Written by `ro_symbols.sh` from the app's symbol maps, so the names are the
Swift names in capitals (`currentRoom` is `CURRENT_ROOM`).

`RobotOdyssey.sym` – the Robotropolis levels, v1.1: engine routines and
variables, the world tables (`OBJ_ROOM`, `ROOM_WALLS`, `TEXT_POINTER_LOW`, …)
and the Level 1 code (`L1_…`, including `L1_MAIN_LOOP` = $0841, one
iteration per tick). `RobotOdyssey_v1.0.sym` – the same for v1.0 (some
$D000 routines a few bytes later). `RobotOdysseyKit.sym`,
`RobotOdysseyLab.sym` – Robot Anatomy/Toolkit and the Innovation Lab worlds.
`RobotOdysseyLoader.sym` – boot loader, file loader (`LOAD_FILES` $4A20),
menu and save/restore at $4000‑$5DFF. Keep it separate: during play that
area is hi‑res page 2, and loader names there would mislabel screen writes.
Names ending in `_Q` are guesses. Add names to `RobotOdyssey/Symbols` and
rerun `ro_symbols.sh`. For Mariani's debugger run `ro_mariani.sh` once
(Docs/Symbols.md, *Symbol files*).
