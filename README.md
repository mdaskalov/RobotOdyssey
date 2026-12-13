# Robot Odyssey

A recreation of [Robot Odyssey](https://en.wikipedia.org/wiki/Robot_Odyssey),
the 1984 Apple II game by The Learning Company where you build circuits inside
robots to escape Robotropolis, for the Mac, iPhone, iPad and Apple TV.

## What it adds to the original

* **Every Apple II version:** 1.0, 1.1 and 2.0 (with its Robotropolis
  Preview), from any disk image format (`.dsk`, `.do`, `.po`, `.nib`, `.woz`).
* **Automatic disk swap:** the loader gets the side it asks for, and a
  storage disk is made when the game needs one.
* **Saved games kept:** what the game writes on its storage disks is kept
  in the disk's own format, and every saved game can be opened and watched.
* **Robotropolis' intro skipped** (it can be switched back on).
* **Smooth movement:** in-between frames glide the objects from one tick to
  the next, at the original pace.
* **Texts antialiased** in a modern monospaced font at the screen's own
  resolution, in place of the Apple's pixels.
* **Wires drawn as wires:** routed out of their pins, around the parts,
  with rounded corners; a wire carrying current glows orange.
* **World explorer:** rooms (as a grid or a map of how they connect), wall
  types, sprites, objects, robots, chips, wires, sounds and texts, each
  room live as the game draws it.
* **Chip viewer:** a chip's program decoded into a schematic with its live
  values, nested chips opened, and a listing of every connection.
* **Reverse burning** in the Innovation Lab: put a burned chip in the
  burner with an empty prototype, and the prototype is wired from the
  chip's program.
* **Modern input:** game controllers as the joystick, the Mac's mouse as an
  Apple mouse card for the game's own mouse mode, the Siri Remote, and
  touch on iPhone and iPad.
* **Display modes:** Color, Color Filled and Mono.
* **The original sound,** made from the speaker's clicks to the CPU cycle.
* **Debugging help:** symbol files for the
  [Mariani](https://github.com/sh95014/AppleWin) debugger, and a switch for
  each native routine to compare it with the original drawing.

## Screenshots

<p>
  <img src="Docs/Screenshots/welcome.png" width="49%" alt="Level 1, room $28: Welcome, Traveler! in the Mac's font">
  <img src="Docs/Screenshots/robot-wiring.png" width="49%" alt="Level 1, room $09: inside the Wallhugger robot, its wires routed out of their pins">
</p>
<p>
  <img src="Docs/Screenshots/explorer.png" width="49%" alt="The world explorer: the current room, the game, the world's lists and its rooms on the map">
  <img src="Docs/Screenshots/chip-view.png" width="49%" alt="Level 1, chip 2 (the Wallhugger's chip) in the chip view: its schematic with live values">
</p>

*Welcome, Traveler! (Level 1, room $28) · Inside the Wallhugger (room $09) ·
the world explorer with the rooms map · Level 1's chip 2 in the chip view.*

## The story

As a kid, this game was one of my favorites, as it was for many like me.
Back then I even skipped school for a few days to figure out how it works.
With a modified ROM that let me break into the game and debug it, I found out
how the rooms and the joined objects work.

Forty years later I came back to finish the job. I took the original disks
apart with an emulator ([Mariani](https://github.com/sh95014/AppleWin)) to step
through the 6502 code, a pile of small [scripts](Data/README.md) to pull out
the files, worlds, sprites and sounds, and a lot of help from
[Claude Code](https://claude.com/claude-code).

Routine by routine, in just two days, we worked out the world format, the
engine, the sound and the loader. This app is the result: the original game,
rebuilt in Swift and running just as it did on the Apple II.

## How it works

The goal is to recreate the game as precisely as possible, straight from the
original disks. The game's own 6502 code runs unchanged on a built-in 6502
emulator ([MOS6502](https://github.com/mdaskalov/MOS6502)) inside an Apple //e
([Apple2Kit](https://github.com/mdaskalov/Apple2Kit)), tick by tick at the
original speed, so every circuit behaves as it did on the Apple. The loader
and the menu run as well, so you can change levels, save and load games
and chips. Texts, sprites and wires are drawn by the Mac in its own
resolution, while the game itself runs exactly as before. If a disk has
been modified, the app notices and leaves the drawing to the original
code.

## Running it

Open `RobotOdyssey.xcodeproj` in Xcode and run the `RobotOdyssey` (Mac),
`RobotOdysseyTouch` (iPhone, iPad) or `RobotOdysseyTV` (Apple TV) scheme.
The original disk images are not included. Put your own dump in
`RobotOdyssey/Resources/` (bundled with the app, ignored by git), or open
the images with *Open Disk Images…* on the Mac, iPhone or iPad.

## Docs

The reverse engineering notes on the disks, the world format, the engine, the
sound and the loader are in [Docs](Docs/README.md).
