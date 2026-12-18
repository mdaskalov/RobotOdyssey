# Robot Odyssey I (Apple II) – The Loader in the App

A world never loads another world itself. It hands back to the loader,
which loads the next level, shows the menu, saves and restores games and
chips (DiskLayout.md, *The loader's requests*). The app runs that part of the
game as original 6502 code, as it runs the worlds' code, so level changes,
the menu, saving and restoring behave as on the Apple, screens and prompts
included. Natives stand in only for hardware the app doesn't have: the boot
ROM, the disk drive and its nibbles.

## From a world to the loader and back

1. The world sets its request (MENU_MODE…) and jumps to `JMP ($03F2)`. The
   app's worlds have the reset vector set as boot stage 2 leaves it, $C600
   (`WorldBuilder.passCopyProtection`).
2. **Boot** (`Loader.boot`, a native at $C600, in place of the slot 6 boot
   ROM and DOS 3.3's boot stage 1): track 0 of the disk in the drive, sector
   0 to $0800 and sectors 1‑15 (DOS order) to $4F00‑$5DFF; the monitor's
   window, I/O hooks and cursor as boot 1's calls to SETKBD, SETVID and the
   end of SETTXT leave them (CHAR_OUT keeps to the window at $20‑$23); X =
   $60; on to BOOT2_ENTRY ($5D00). Boot 1 skips the ROM's display switches,
   so the screen stays as the world left it.
3. **Boot stage 2** runs as 6502 code: it points the reset vector at $C600,
   reads track 1 to $4000‑$4EFF through RWTS, runs the copy check and jumps to
   LOADER_START.
4. **The loader** (and the menu, when it loads it) runs as 6502 code, on the
   keyboard the viewer types to.
5. **START_WORLD** ($456C) jumps to WORLD_START ($0803): `GameLoop` sees the
   jump, tells the world by its code at $0803 (`Loader.world`: the catalog
   world whose code file is there), checks its engine as the loader's
   `CodeCheck` does (the world may be another engine build: levels, kit, lab)
   and lets its start‑up code run; when it arrives at its main loop, the
   natives its check allows go in and the ticks run on. The viewer selects
   that world in the sidebar and goes on with the game (`followLoader`).

While the loader runs (and while a world it started runs its start‑up code)
the canvas shows the page on screen, the sidebar's *Game* status the request
(“The loader: on to the next level…”), and the arrow keys are the Apple's
(← $88, → $95, ↑ $8B, ↓ $8A: the menu's cursor) instead of I J K M. The
speaker's clicks of the loader's own code (CHAR_OUT's bell, the menu's and
the intro's tunes) are streamed to the cycle as the loader runs
(`GameLoop.takeSpeaker`, `SpeakerStream`, Sound.md *In the app*), so each
tune is heard with its picture.

## The natives (`Loader.install`)

| Address | Stands in for | Does |
|---|---|---|
| $C600 SLOT6_BOOT | boot ROM, boot stage 1 | as above |
| $5A00 RWTS | DOS 3.3's RWTS | the IOB at A:Y: seek (0), read (1), write (2) or format (4) on the drive's disk at once; the IOB's return code ($10 write‑protected, $40 drive error) and the carry as RWTS leaves them |
| $5D58 BOOT_COPY_CHECK | the nibble check at boot | goes on at BOOT_COPY_DONE ($5DD3) with the carry set: the check passed |
| $6255 MENU_COPY_CHECK | the menu's check | returns with the carry set |
| $4B85 AWAIT_SIDE | swapping disks | puts the disk WANTED_SIDE ($0E) asks for in the drive, then the original code runs: it reads the side and finds it |
| $4550 PLAY_INTRO | – | steps over START_CHOSEN_WORLD's `JSR $6000`: Robotropolis' intro (pictures, wipes and tunes in the menu's bytecode, 26 s) doesn't play; a key press ends it on the Apple too. The one with original code to fall back to: switched off in the sidebar's *Native routines* (`Apple2Machine.switchedOff`, `Loader.skipIntro`), the intro plays – 7 tunes, 25,966 clicks in v1.1 |
| $0A71 DRAW_PICTURE | the menu interpreter's op 00 | the picture in Swift, at once (`Loader.menuNatives`, Natives/MenuDrawing.swift): the menu's frame, the title's five pictures (into the wipe's buffer), the intro's eight. On the Apple 0.07‑0.34 s each, while the intro's tunes wait |
| $0D21 XOR_BLOCK | op 06 | the block XORed onto page 1 at once: the menu's highlight, the intro's flashing between its short tunes (22 ms each on the Apple, two in a row) |

The disk natives (RWTS, v2.0's Disk II driver) take and put the buffer as
the CPU's loads and stores would (`Machine.cpuView`, `Machine.cpuStore`):
at $D000‑$FFFF through the language card's switches, not `cpu.mem`. The
save reads bank 1 write‑protected (`BIT $C088`), v1's restore writes it with
the ROM read (`BIT $C089` twice): both leave the card out of `cpu.mem`,
whose $D000 page then holds a stale bank 2 (the engine).

DRAW_PICTURE and XOR_BLOCK run where the routine's code is the menu's
(`Routine.code`, the same in v1.0 and v1.1): at those addresses a world has
code of its own (the hooks stay; the bytes last checked are kept, so a
world's code is hashed once). Like the engine's natives they leave memory as
the original (`loader_check`'s *menu natives*: each call against the
original run on a copy), take no time and have switches under *Loader*;
off, the original draws. With them the intro takes 24.0 s instead of 26.0:
its tunes no longer wait for the pictures (Sound.md). The wipe (op 01, 1.2 s
at the intro's start, its iris of circles) stays the original's: its time
is the effect.

### The loader's texts on the native layer

The loader's messages, prompts and directories are CHAR_OUT's ($4F06, boot
stage 2): one letter a call, from its own 7 × 8 font (CHAR_FONT, $5100,
capitals on lines 0‑6, descenders on line 7: the game's cell) at the cursor
(CH, CV at $24/$25) in the text window ($20‑$23), on page 1 (page 2 with
CHAR_PAGE's bit 6). Unlike DRAW_TEXT, which ORs its letters into the page,
CHAR_OUT writes the whole cell: the glyph EOR CHAR_INVERSE, or a solid block
for the name input's cursor (CHAR_BLOCK); controls clear, move back, beep.

While the loader runs (from a world's exit until it starts the next world)
the machine keeps the pages' layers for it (`Machine.keepLoaderLayers`,
Frontends.md "The native layer"): CHAR_OUT is an Apple2Kit native, run where
a JSR calls it (`Machine.followLayers`, Natives/LoaderText.swift): the
letter it is about to draw ($A1‑$FF, normal, not a block) is read, placed
where CHAR_PRINT places it (`Loader.charOutLetter`); its code draws the cell
on the page as ever, and the letter goes among the texts, which the canvas draws
in SF Mono Medium. Spaces, inverse letters, the cursor and the controls stay
the Apple's pixels. The letters own their cells (`PageLayers.textsOwnCells`):
a letter's cell is then black on the page, its bytes as the code drew them
kept with the layers, and the letter takes the place of the letter in it;
anything the code writes into its cell later (a space over it, the cursor,
backspace's clear, a picture; Apple2Kit's `onPageWrite`) takes it off layer
3, the rest of the cell back on the page as the code drew it: the Apple's
pixels. CLEAR_SCREEN ($4824) empties page 1's texts. CHAR_OUT has a switch
under *Loader*, marked as drawing on the native layer; off, its letters are
the Apple's pixels from the next one on. Followed only where its code is the
loader's (fingerprint $4F06‑$4F08, $4F0C‑$50DF, the same in every v1.0 and
v1.1 dump; v2.0's differs). `loader_check`'s *texts* checks the save's
prompts: each letter's cell is black on the page and holds its glyph as
drawn, no glyph is left as the Apple's pixels, none with the switch off.

The menu's DRAW_PICTURE and XOR_BLOCK are natives too, where a JSR calls
them: Swift in place of their code (`MenuDrawing.installMenuNatives`).

The disks are what `DiskDrive` has on its shelf: every disk open in the app
– the program sides of all versions and all storage disks. The loader runs
the world's version; where it asks for a side it gets that version's, else
the same side of another version of its family (v1.0 and v1.1; v2.0 alone),
and the game goes on in that version once the loader boots from it. Disks
of the other family aren't offered: the loader can't read them. The program disk is write‑protected,
as the originals are. Sectors are by track and the loader's sector number,
which is a page's place in its track (`DiskSectors.page`: the physical
sector `pageSectors[k]`, as RWTS's skew table $5CB8 has it). The disks are
the kit's `DiskSectors`, so any image the kit reads works (.dsk/.do/.po,
.nib, .woz); what the game writes on a storage disk is kept in the disk's
own format (a .woz stays a .woz).

Where the loader asks for a disk and waits for Return (“Insert Robot
Odyssey STORAGE disk and press RETURN”), Return finds the disk asked for in
the drive. Where it needs the disk it has (the next level), it doesn't ask.
The one prompt that takes any disk – loading a chip from side 2's library or
a storage disk – reads the disk in the drive: the sidebar's *Drive* puts
another in.

## The storage disk

The drive gets the loaded storage disk named `save.dsk`, else the first
storage disk loaded; another put in with *Drive* is the one the loader gets
from then on. Without one it makes a blank `save.dsk` (as the
loader's NEW_STORAGE_DISK would, `DiskDrive.blankStorage`) when the loader
first asks for a storage disk. The loader's *C* (“to Create a New STORAGE
disk, insert a BLANK disk and press C”) formats the storage disk, after the
game's own warning that it will be erased.

What the game writes stays with the drive; after each run of the loop the
viewer keeps a written disk in the app's own folder, `Application
Support/Storage Disks/` in the app's container (`StorageDisks`), under the
disk's name, and reads its saved games again (the sidebar's *Saved games*).
At launch the app loads that folder first; a storage disk of a name already
loaded is left out, so the app's copy stands in for the bundled `save.dsk`
or a disk opened, which stay as they were.

## What differs from the worlds the app starts itself

The sidebar's worlds are built by `WorldBuilder` (levels 2‑5 from untouched
previous levels, by their exit code). A level entered through the loader is
the authentic one: the loader loads only the new level's rooms, texts and
code, so the previous level's code beyond the new one's end and the $1A50
piece's variables stay (WorldBuilder clears $0803‑$1FFF and reloads the
engine), track 0 sector 0 is at $0800‑$0802, BOOT_CHECK_RESULT is shifted
once more, and the objects and engine variables are as the player left them.
A world chosen in the menu keeps the menu's pictures where its own files
don't reach ($8ED9‑$8EEF for Level 1).

## Version 2.0

v2.0's loader is another program (DiskLayout.md, *Version 2.0*): its own
boot sector, boot stage 2 scanning the slots for ProDOS block devices, a
loader that reads 512-byte blocks through a ProDOS Disk II driver, three
sides. `Loader.install` puts in v2.0's natives when the drive's disks are
v2.0 (`Loader20Symbols`):

| Where | What |
|---|---|
| $C600 (boot ROM) | track 0's physical sector 0 to $0800, the ROM's zero page; the boot sector's own code runs (a storage disk in the drive: side A goes in) |
| $C65C (the ROM's sector read) | the sectors the boot sector asks for, to the page in $26/$27, then on at $0801 |
| $5F00 (BOOT2_SCAN) | the units as the slot scan leaves them on an Apple with the drive's Disk II in slot 6 (the machine has no Disk II ROM for it to find): $E0 the boot unit, $E1 slot 6 drive 1 again, no drive 2; then BOOT2_LOAD |
| $52C8 (Disk II driver) | status, read, write, format of a block on the drive's disk at once (`DiskDrive.read/write(block:)`), the driver's errors ($27 I/O error, also for a unit other than slot 6 drive 1; $28 drive 2, $2B write-protected, $2F no disk) |
| $5A00 (FORMATTER, where the loader loaded it) | formats the storage disk at once (the save prompt's *C*), as v1's RWTS does |
| $6205 (MENU_COPY_CHECK) | returns with the carry set: passed |
| $FB1E (the monitor's PREAD), from the menu | paddle X's count from the game port, to the cycle as the monitor's loop counts: the menu's joystick test |
| $4CAA (AWAIT_SIDE) | the disk WANTED_SIDE names goes in (0-2 the sides, $11 a storage disk) |
| $457A (`JSR MENU_TITLE`: PLAY_INTRO) | stepped over, as in v1 (switchable) |

Every world starts through START_WORLD at $45B5 (`GameLoop` follows it
there); `Loader.world` tells which by WORLD_INDEX, the levels by their
code. The loader prints with its own CHAR_OUT at $0300 (the text routines
boot stage 1 copies there): like v1's, a traced native puts its letters
on the texts' layer (`Loader.charOutLetter20`, the same switch, CHAR_OUT),
v1's rules but with the whole screen for its window and an underline for
its cursor; CLEAR_SCREEN ($48F2) empties page 1's texts.

The storage disk is v2.0's own format (DiskLayout.md, *Version 2.0*): the
drive gets the loaded v2.0 storage disk named `save-2.0.dsk`, else the
first one, else makes `save-2.0.dsk` as the loader makes one (blocks 0-2:
its boot code with side $11, spaces). The loader reads it through unit $E1,
the drive itself (the slot scan's second entry). *C* formats it, after the
warning. What the game writes is kept as for v1 (`StorageDisks`), and its
saved games are read again: `WorldBuilder20.savedGames` restores each used
slot as the loader does from the menu – side A booted, TEXT_INIT, then the
loader's RESTORE_SLOT ($448F) with the slot's letter, to WORLD_START (RETURN
where it asks for the program disk). The lab's games need side B.

`WorldBuilder20` builds v2.0's worlds the same way: side A boots to the
loader once, then each world is loaded by the loader's code from
START_CHOSEN_WORLD ($4563, WORLD_INDEX set) to WORLD_START, levels 2-5 from
the level before after its exit code, from NEXT_LEVEL_REQUEST ($409B). Level
1 so loaded equals what the real Disk II emulation of the `.woz` loads
through the menu (`Data/ro_boot.sh`) in its code, world and engine; the
language card differs only in chips 4-7's unused bytes (the title's
leftovers).

## Checked

`Data/loader_check.sh` drives the original loader headless (v1.1 4am crack
and v1.0, Ro1v10): levels 1‑4 run their exit code and the next level
arrives at its main loop and runs; Level 1 saves (Esc S) on a new storage
disk and the slot read back (`savedGames`) holds the world and bank 1
exactly as they were at the exit; Esc Esc gives the menu, and each of its five worlds starts and
runs; the saved game restored from the menu (Robotropolis, O, A), after its
first tick, equals `WorldBuilder`'s saved game after its first (started with
the random generator where the restore found it) but for the loader's own
bytes (SLOTS_USED, BOOT_CHECK_RESULT, the boot sector at $0800,
COPY_PROTECTION_OK's low bits), bank 1 included; *C* makes a new storage
disk holding just the new game, the rest of it a blank storage disk's.

`Data/loader_check20.sh` does it for v2.0 (the three sides): every world
built; levels 1-4 run their exit code and the next level arrives (through
the reboot, boot stage 1 skipping the scan) and runs; from Level 1's menu
(Esc Esc) each of the ten menu entries chosen with Space starts the world
it names (the Preview included), which runs; the save's prompts' letters
are on the texts' layer, none with CHAR_OUT switched off; Level 1 saves
(Esc S) on a new storage disk and the slot read back (`savedGames`) holds
the world and bank 1 exactly as they were at the exit; the saved game restored from the
menu (Robotropolis, O, A), after its first tick, equals `WorldBuilder20`'s
saved game after its first but for COPY_PROTECTION_OK's low bits, bank 1
included; *C* makes a new storage disk holding just the new game, the rest
of it a blank storage disk's.
