# The codebase (branch `layers`, 2026‑11‑24)

An overview of the Swift sources: what each part does, how a room gets
from the disks onto the canvas, and what was cleaned up. Details are in the
other documents (README.md lists them).

## Packages and targets

| | |
|---|---|
| `MOS6502` (github.com/mdaskalov/MOS6502) | the NMOS 6502: `CPU6502`, `call(_:stopAt:maxSteps:)` |
| `Apple2Kit` (local `../Apple2Kit`) | the //e without ROMs (`Apple2Machine`): memory, language card, soft switches, video, speaker, mouse card, the shadow of the hi‑res pages, hooks and traced natives, `SymbolMap`/`RAM`, `HiresScreen`/`Screen`, `SpeakerRenderer`/`SpeakerStream` |
| `RobotOdyssey` (macOS) | everything in `RobotOdyssey/` |
| `RobotOdysseyTouch` (iOS), `RobotOdysseyTV` (tvOS) | the same folder without the Mac's window, menus and panels (`ContentView`, `GameCommands`, `RobotOdyssey.swift`, `VolumeMenuItem`, `CurrentRoomPanel`, `ChipView`, `WorldMapView`, `WorldPanel`, `WorldView`), plus their own `*ContentView` on `ViewerModel` and `RoomCanvas` |

The tools in `Data/` (`*_check.sh`, `ro_*.sh`) compile `Engine/`,
`Natives/`, `Symbols/` and the model files with `swiftc` (Data/README.md),
so those folders must not use SwiftUI.

## Folders

**Model/** – the disks and the worlds as data.

| File | |
|---|---|
| `DiskImage` | a .dsk: sectors, its role (a program side, a storage disk) |
| `GameCatalog` | the loader's file table: which segments make which world, chips, saved games |
| `WorldBuilder` | builds the worlds of a `DiskSet` as the loader would (memory, bank 1, `CodeCheck`) |
| `World` | one world's 64K + bank 1, read by name: objects, rooms, texts, wires, sprites, colour patterns, code rooms, what the player carries |
| `WorldMap` | the rooms laid out by their exits (simulated annealing, fixed seed) |
| `Robot` | the robots' objects, state offsets and sprites per engine |
| `Chip` | the 8 chips as the world has them (`ChipSlot`: pages by `ChipSymbols`, bank 1, the chip table, the pins' wires) and their programs parsed (`ChipProgram`, `ChipParser`: Data/ro_chip_disasm.py's parsing ported, its names); `ChipSlot.listing` describes a program JSON‑like, by what writes each input and where each output goes |

**Symbols/** – the game's memory by name (Symbols.md). `GameSymbols`
(engine main, world image, zero page), `LevelsSymbols`/`KitSymbols`/
`LabSymbols` with `EngineSymbols` (what the engines share at other
addresses), `ToolSymbols` (the player's tools, which the Preview's
`Preview20Symbols` hasn't) and `ChipSymbols` (the chips, mapped in v2.0's
levels and lab so far), `LoaderSymbols`/`Level1Symbols`, `Variant`
(engine × version → map), `GameSounds` (the sound tables, named). Routines that natives stand
in for carry their code's fingerprint. Most names are used only by the
`.sym` files for Mariani: they are kept on purpose (every routine found
gets mapped).

**Engine/** – the Apple running the game.

| File | |
|---|---|
| `Machine` | `Machine` (an `Apple2Machine` + natives, hooks, `PageLayers`, the drive), `DrawPhase` (finds a world's draw phase), `DrawnSprite`, `GameScreen` (a world after its start‑up code: draws rooms, makes loops) |
| `GameLoop` | the main loop tick by tick, paced by cycles; the watched room, previews, the loader's hand‑over |
| `PageLayers` | the canvas's layers of each page: the page (layer 0), the texts, the sprites' layer (1, Apple2Kit's byte layers); `PageFrame` (the page with its bytes' layers, the texts), `NativePage` |
| `DrawnText` | a text DRAW_TEXT / DRAW_BIG_TEXT / CHAR_OUT drew, laid out as the code lays it out (the texts) |
| `Loader`, `DiskDrive` | the loader as 6502 code with natives for the boot ROM, RWTS and the copy checks; the drive and its disks |
| `AppleMouse` | the mouse card as the game uses it |
| `SoundPreview`, `SpeakerRenderer` | a sound of a world's table played alone by PLAY_SOUNDS; its clicks as samples |
| `RAM` | symbol shorthands on Apple2Kit's `RAM` and on `[UInt8]` |

**Natives/** – Apple2Kit natives, run where a JSR calls a routine
(Frontends.md): the engine's run the original code, drawing on a layer;
the menu's draw in Swift in place of theirs.

| File | Routines |
|---|---|
| `Natives` | `Native` (the list per variant), `CodeCheck` (which natives a world's code allows) |
| `LoaderText` | CHAR_OUT's letters among the texts |
| `MenuDrawing` | the menu's DRAW_PICTURE and XOR_BLOCK |

DRAW_TEXT (big text too), DRAW_SPRITE_COLOUR and the robot drawing are
declared in `Natives`, each with its layer (`Native.layer`); the texts are
`DrawnText`, the layers `PageLayers` (names, and `screen(_:hiding:)` for the
sidebar's eye buttons).

**Viewer/** – SwiftUI. `ViewerModel` (state: disks, worlds, the loop, the
images, the mouse), `RoomCanvas` + `NativeLayer` (layers 1–2 as an image,
3–4 drawn over it; `PatternColour` gives a big text its colour), `RoomCell`/
`RoomImage` (thumbnails), `RoomContents` (what is in the selected room),
`WorldView`, `WorldPanel` (the details), `ChipView` (a chip chosen in the
details' Chips, over the room: its schematic laid out by `ChipLayout`, the
parts turned by `ChipLayout.turns`, its listing), `CurrentRoomPanel` (the sidebar),
`WorldMapView`, `DisplayFrames`, `MouseCapture`, `WindowSizer`.

## From the disks to the canvas

```
disk images ─ WorldBuilder ─▶ World (memory, bank 1, CodeCheck)
                                 │
                          GameScreen: start-up code once ($0803 → main loop),
                                 │     natives installed
          ┌──────────────────────┼────────────────────────┐
     render(room:)        drawRoomOnly(room:)          loop(room:drive:)
   the draw phase        DRAW_ROOM_TILES/TEXTS/        GameLoop: ticks;
   (all its code)        OBJECTS only                  shownFrame / previewFrame
          │                      │                        │
   thumbnails (prepareRooms),   code rooms, a draw     PageFrame: page, texts,
   the canvas when no loop      phase that fails       bytes' layers
          └──────────────────────┴───────────┬────────────┘
                                       ViewerModel
                                 RoomCanvas (+ NativeLayer), RoomCell
```

Everything drawn is drawn by the game's own 6502 code (on the page, or on
a layer where a native says so). The only Swift that puts pixels on a page
is the texts', the menu's natives and `TileSwatch`, which fills a
screen with a colour's four pattern bytes for the wall‑type swatches.

## Cleaned up (2026‑11‑24)

* **`RoomRenderer` removed.** The static Swift renderer (tiles, texts,
  sprites, big text; its wire drawing already commented out) served only
  code rooms, rooms whose draw phase failed, and `colour(_:)`. Instead,
  `GameScreen.drawRoomOnly(room:)` runs the engine's own DRAW_ROOM_TILES,
  DRAW_ROOM_TEXTS and DRAW_ROOM_OBJECTS on the started world. These need
  the start‑up state: DRAW_ROOM_TILES jumps through DRAW_VECTOR, which
  every world's start‑up code sets ($B6B8); on the bare disk image it is 0
  (a BRK at $0000). Compared with the old renderer on all 576 rooms of the
  nine v1.1 worlds: identical but room $3F in levels 2‑5 (their start‑up
  code moves objects there), 0.14 s for all of them. Without a
  `GameScreen` (no main loop found, which no known world hits) the room is
  blank and the note says why.
* `World.colourPattern(_:)` replaces `RoomRenderer.colour`; `World.drawList`
  and `World.looseWire` (the renderer's only) are gone.
* Unused: `Machine.mousePlugged`, `GameLoop.cyclesIntoTick` removed.
* `SpeakerRenderer.swift` moved to `Engine/`, `PatternColour.swift` to
  `Viewer/` (neither is a native); their comments no longer speak of a
  native PLAY_SOUNDS.
* Docs: Engine.md's table of natives is the branch's; Robots.md,
  WorldFormat.md and README.md no longer name `EngineGraphics` or
  `RoomRenderer` as current code.

## Candidates left

* **`ViewerModel`** (1160 lines) holds loading, images, room preparation,
  the running game and the mouse. Its sections could become extensions in
  files of their own (`ViewerModel+Images`, `+Game`, `+Mouse`); the stored
  properties stay in the class.
* **Engine.md "The hybrid engine"** still describes main's natives (the
  ports of input, motion and sound, `Engine.elapsed`) below the branch's
  table; rewrite it for the natives that draw on layers.
* `Data/ro_render.py` and `ro_verify.py` (the Python renderer and its check
  against the engine) stay as research tools; nothing in the app depends on
  them.
