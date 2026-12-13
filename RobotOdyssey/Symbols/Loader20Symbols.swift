import Apple2Kit
import Foundation

/// Version 2.0's loader by name (Docs/DiskLayout.md, *Version 2.0*): its
/// own boot stage 1 (track 0 sector 0), boot stage 2 and the block drivers
/// ($5100-$5FFF), its text routines (copied to $0300-$07FF), the loader at
/// $4000-$51FF (blocks 48-56) and the menu ($6000).  It reads 512-byte
/// ProDOS blocks, not tracks: the app runs it as 6502 code with natives for
/// the boot ROM, the Disk II driver, the menu's copy check, PREAD, the disk
/// swaps and the intro (`Loader.install`).  Found with `Data/ro_boot.sh` and
/// `Data/ro_files20.py`.
nonisolated final class Loader20Symbols: SharedSymbolMap {
    static let map = Loader20Symbols()

    /// The loader as boot stage 2 loads it: blocks 48-56 at $4000.
    static let loader = (block: 48, address: 0x4000, length: 0x1200)

    /// The side wanted (0-2: A-C; $11 a storage disk), or the index of the
    /// unit to look at next ($10 on).
    let wantedSide = Byte(0x0E)
    /// The letter chosen in a directory, from 0 (A): a game's or chip's slot.
    let chosenSlot = Byte(0x0F)
    /// Where CHAR_OUT prints next: the column (0-39) and the row (0-23).
    let cursorColumn = Byte(0x24)
    let cursorRow = Byte(0x25)
    /// CHAR_OUT's modes (TEXT_INIT: $20, 0, 0): the page's high byte ($20;
    /// $40 page 2, control $10), the mask its glyphs and clears are EORed
    /// with ($00; $7F inverse, control $09), bit 7 set: the cursor, the
    /// glyph's bottom line drawn solid (control $0E).
    let charPage = Byte(0xF5)
    let charInverse = Byte(0xF6)
    let charCursor = Byte(0xF7)
    /// The ProDOS driver call: command (0 status, 1 read, 2 write, 3
    /// format), unit (slot × 16, bit 7 drive 2), buffer, block.
    let blockCommand = Byte(0x42)
    let blockUnit = Byte(0x43)
    let blockBuffer = Word(0x44)
    let blockNumber = Word(0x46)
    /// The units boot stage 2 found ($E0 the boot unit first, 0 ends), and
    /// where the loader looks for disks ($D0 + `wantedSide`).
    let units = Table(0xE0)
    /// The units' count, as boot stage 2's scan adds them.
    let unitCount = Byte(0xDF)
    /// 1 for each entry of the directory shown that is used.
    let slotsUsed = Table(0x02E0)
    /// The text routines (copied there by boot stage 1 from $5A00-$5EFF;
    /// the same on the three sides).  CHAR_OUT: prints character A (bit 7
    /// ignored) on the hi-res page CHAR_PAGE at column CH, row CV ($24/$25),
    /// the whole screen (no window): a letter ($20-$7F) overwrites its cell
    /// (7 × 8, the glyph EOR CHAR_INVERSE, the bottom line solid with
    /// CHAR_CURSOR), then CH moves on, wrapping to the next row and from the
    /// last to the first (no scrolling).  Controls ($00-$1A, CHAR_CONTROLS):
    /// $01 TEXT_INIT, $05 clear to the screen's end, $07 beep, $08 back, $09
    /// inverse on/off, $0A down, $0C clear to the line's end, $0D new line,
    /// $0E cursor on/off, $10 page 1/2, $15 forward, $1A clear the screen.
    /// A, X, Y kept.  Its letters are drawn on the native layer (`Loader.charOutLetter20`).
    let charOut = Routine(0x0300, code: 0x0300 ..< 0x03EB, 0x0400 ..< 0x0466, md5: "5b79244c493acadeb2ad49c7a22bcb30")
    /// Sets up CHAR_OUT: page 1, normal, no cursor.
    let textInit = Routine(0x0310)
    let charPrint = Routine(0x03B0)
    /// The line address of row CV's top line on CHAR_PAGE, in $26/$27.
    let charRow = Routine(0x0422)
    /// The controls' routines, low byte − 1 (high byte $03), $00-$1A.
    let charControls = Table(0x044B)
    /// The glyphs of $20-$7F, 8 bytes each from the top line: at $0500 +
    /// (code − $20) × 8, but those of $2F, $3F … $7F at $04C8, $04D0 …
    /// $04F0 (their places are the text page's screen holes, which boot
    /// stage 1's copy leaves alone).
    let charFont = Table(0x0500)
    /// The copy protection's result (bit 7: passed), as in v1.
    let menuCheckResult = Byte(0x02CE)
    // MENU_MODE ($02D0, the request) and MENU_MODE_CHECK ($02CF) are
    // GameSymbols': boot stage 1 skips the slot scan where MENU_MODE_CHECK =
    // MENU_MODE EOR $CF; the loader takes MENU_MODE as a request where
    // MENU_MODE = MENU_MODE_CHECK EOR $A5 and $9500-$9BFF adds up to $F5
    // (the engine is there), else starts with 0, and dispatches by it ($4041).
    /// The boot sector's code: reads physical sectors 2, 4 … E, 1, 3 … F to
    /// $5100-$5FFF through the ROM's sector read, then BOOT2_SCAN.
    let boot1 = Routine(0x0801)

    let loaderStart = Routine(0x4000)
    /// The menu's choice in A: the world (WORLD_INDEX = choice + 4, 0 for
    /// Robotropolis).
    let loaderRestart = Routine(0x4003)
    let loaderEntry = Routine(0x4006)
    /// Back to the menu (after a disk error, or Esc at a prompt).
    let toMenu = Routine(0x404D)
    let loaderDispatchLow = Table(0x4088)
    let loaderDispatchHigh = Table(0x408F)
    /// The next level (NEXT_LEVEL): its script (NEXT_LEVEL_LOW/HIGH), then START_WORLD.
    let nextLevelRequest = Routine(0x409B)
    let nextLevelLow = Table(0x40AB)
    let nextLevelHigh = Table(0x40B0)
    let loadLevel2 = Routine(0x40B6)
    let loadLevel3 = Routine(0x40C2)
    let loadLevel4 = Routine(0x40CE)
    let loadLevel5 = Routine(0x40DA)
    let loadEnding = Routine(0x40E6, guess: true)
    /// Request 4: asks for the storage disk (or a new one: C), shows its
    /// games, asks for a letter and a name, then SAVE_GAME_WRITE.
    let saveGame = Routine(0x4108)
    /// The header (SAVE_HEADER: chip table, four engine variables,
    /// WORLD_INDEX), then the directory, the header, $D000-$EFFF (bank 1),
    /// the world and $0B00-$1FFF to the slot.
    let saveGameWrite = Routine(0x4155)
    /// Request 6: chip NEXT_LEVEL on a storage disk: its directory, its
    /// program ($D000 + $400 × chip, bank 1) and SAVE_HEADER (its 8 bytes of
    /// the chip table; in the lab 2 bytes and 300 of the lab's at $7A98…).
    let saveChip = Routine(0x419C)
    /// Request 5: a disk with saved chips (side B's library or a storage
    /// disk), the chip chosen into chip NEXT_LEVEL.
    let loadChip = Routine(0x4260)
    /// Back to the world after saving or a chip: COPY_PROTECTION_OK's bit 7
    /// set, the world's side, then RESTORE_LOAD_CODE.
    let returnToWorld = Routine(0x436F)
    /// The code of world WORLD_INDEX (0-5, LOAD_CODE_L1…) again, START_WORLD.
    let restoreLoadCode = Routine(0x437E)
    let loadCodeLow = Table(0x438F)
    let loadCodeHigh = Table(0x4395)
    /// LOADER_RESTART: WORLD_INDEX from the menu's choice (0 Robotropolis,
    /// else choice + 4); Robotropolis and the lab ask Return (go) or O (a
    /// saved game: RESTORE_GAME), the others start at once.
    let menuChoice = Routine(0x43CE)
    /// O: asks for the storage disk, shows its games, asks for a letter, then
    /// RESTORE_SLOT.
    let restoreGame = Routine(0x445E)
    /// Slot CHOSEN_SLOT: its header to SAVE_HEADER and, if it is a game of
    /// the world chosen (WORLD_INDEX 5: the lab's; 0, Robotropolis: any
    /// other), RESTORE_LOAD.
    let restoreSlot = Routine(0x448F)
    /// "Not a saved game", then the storage disk again.
    let notASavedGame = Routine(0x44AE)
    /// Jumps to the routine at A:Y (high, low), language card bank 2 read.
    let jumpAY = Routine(0x44DA)
    /// WORLD_INDEX from the header; $0B00-$1FFF, the world and $D000-$EFFF
    /// (bank 1) from the slot, the engine from the program disk (the lab's
    /// for 5, else the levels'), the header's values back (the chip table,
    /// HELD_OBJECT, GRABBED_OBJECT, HELD_DX/DY), MENU_CHECK_RESULT into
    /// COPY_PROTECTION_OK, RESTORE_LOAD_CODE.
    let restoreLoad = Routine(0x44E7)
    /// Starts the world chosen (WORLD_INDEX): its side, its script, START_WORLD.
    let startChosenWorld = Routine(0x4563)
    /// Robotropolis: `JSR MENU_TITLE` plays the intro (`Loader.install` steps over it).
    let playIntro = Routine(0x457A)
    /// The scripts of the worlds the menu starts, by WORLD_INDEX (4: Level 1).
    let loadWorld = Routine(0x45A4)
    /// Language card bank 2 read and written, the keyboard strobe cleared,
    /// `JMP WORLD_START`: every world starts here.
    let startWorld = Routine(0x45B5)
    let worldScriptsLow = Table(0x45BD)
    let worldScriptsHigh = Table(0x45C7)
    let loadPreview = Routine(0x45D5)
    let loadLevel1 = Routine(0x45EF)
    let loadLab = Routine(0x4630)
    let loadAnatomy = Routine(0x4662)
    let loadWiring = Routine(0x466E)
    let loadSensors = Routine(0x467A)
    let loadToolkit = Routine(0x4684)
    let loadCircuits = Routine(0x4690)
    let loadTeamwork = Routine(0x469C)
    let loadChipDesign = Routine(0x46A6)
    /// Inline: the files to read (count, command, the entries' addresses);
    /// carry set: a disk error.
    let loadFiles = Routine(0x4B03)
    /// WANTED_SIDE for WORLD_INDEX: side A for 0-4, B for 5, 6 and 13, C for 7-12.
    let worldSide = Routine(0x4C6C)
    /// Reads block 0 to $0800: the side is $0802 if $0803 = $0802 EOR $A5.
    let readSideID = Routine(0x4C84)
    /// Looks for the disk of WANTED_SIDE in the units' drives, asks for it
    /// until it is in (AWAIT_SIDE is where the drive takes it).
    let awaitWorldSide = Routine(0x4CA5)
    let awaitSide = Routine(0x4CAA)
    /// Empties the chips whose bits are set in A (bit 7 chip 0).
    /// The copy of the 6 inline bytes' block (source, destination, length).
    let copyInline = Routine(0x46E9)
    /// Points the file entries of a saved game ($500F-$5024) at slot
    /// CHOSEN_SLOT: its blocks from 48 + 55 × slot (`gameSlot`).
    let gameSlotFiles = Routine(0x4740)
    /// The same for a chip slot ($4FF1, $4FF7): 3 blocks from 9 + 3 × slot,
    /// on a Disk II; the chip's place in bank 1 ($D000 + $400 ×
    /// NEXT_LEVEL).
    let chipSlotFiles = Routine(0x477A)
    /// A:X, Y: chip NEXT_LEVEL's 8 bytes of the chip table.
    let chipTableEntry = Routine(0x47AE)
    /// Waits for a key; carry set for Esc.
    let getKey = Routine(0x47BB)
    /// Waits for Return (carry clear) or Esc (set).
    let waitReturn = Routine(0x47CE)
    /// Asks for a letter into CHOSEN_SLOT: A-D (games, $47E6), A-M (chips,
    /// $47F1), A-Z on a unit other than a Disk II; Esc: carry set.
    let chooseGameLetter = Routine(0x47E6)
    let chooseChipLetter = Routine(0x47F1)
    /// Reads a name of up to 15 letters into CHOSEN_SLOT's directory entry; Esc: carry set.
    let inputName = Routine(0x4813)
    /// Clears hi-res page 1 and shows it, full screen.
    let clearScreen = Routine(0x48F2)
    /// CLEAR_SCREEN, then PRINT_AT.
    let clearPrint = Routine(0x4913)
    /// Prints the inline text (last letter with bit 7 set) at row A, column
    /// Y ($491E: column Y; $4920: where the last ended) with CHAR_OUT ($0300).
    let printAt = Routine(0x491C)
    let printInline = Routine(0x4920)
    /// A directory (block 7 games, 8 chips, at $5A00): a letter and the
    /// entry's 15 letters each, SLOTS_USED.
    let showDirectory = Routine(0x4A42)
    /// If CHOSEN_SLOT is used, asks whether to replace it (Y/N).
    let replaceOld = Routine(0x4ABC)
    /// Asks for the storage disk ($4CEA: RETURN; $4CF9 after checking the
    /// program disk: RETURN or C, STORAGE_PROMPT), then AWAIT_SIDE.
    let awaitStorage = Routine(0x4CEA)
    let awaitStorageOrNew = Routine(0x4CF9)
    /// "OR to Create a New STORAGE disk, insert a BLANK disk and press C":
    /// RETURN (carry clear) or C: the warning, then NEW_STORAGE_DISK.
    let storagePrompt = Routine(0x4D68)
    /// Formats the disk (LOAD_FILES' command 3) and writes blocks 0-2 from
    /// $5A00: spaces, STORAGE_BOOT at the start (`DiskDrive.blankStorage20`).
    let newStorageDisk = Routine(0x4EAF)
    let clearChips = Routine(0x4EDE)
    /// A new storage disk's first block: its boot code and side $11.
    let storageBoot = Table(0x4F1C)
    /// The file entries: block, address, length (6 bytes each).
    /// The offset of each entry in a directory's block: 18 bytes each.
    let directoryOffsets = Table(0x4FCB)
    /// The file entries: block, address, length (6 bytes each).  $4FE5 the
    /// game directory (block 7), $4FEB the chip directory (8), $4FF1/$4FF7 a
    /// chip slot's program and header, $500F-$5021 a game slot's $D000,
    /// $6000, $0B00 and header (SAVE_HEADER).
    let fileTable = Table(0x4FE5)
    let blockIO = Routine(0x5200)
    /// The Disk II formatter (block 110, loaded to $5A00-$5FFF by
    /// AWAIT_STORAGE_OR_NEW's check of the program disk; $5057 its entry):
    /// LOAD_FILES' command 3 on a Disk II calls it with A the unit; it
    /// writes the tracks' nibbles itself (`Loader.format20`).
    let formatter = Routine(0x5A00)
    /// The ProDOS Disk II driver (the command and its parameters in zero
    /// page): a native (`Loader.blockDriver`).
    let diskDriver = Routine(0x52C8)
    let seekTrack = Routine(0x5422)
    let readAddressField = Routine(0x5698)
    let readDataField = Routine(0x56FD)
    /// Boot stage 2: finds the units in the slots, then BOOT2_LOAD.
    let boot2Scan = Routine(0x5F00)
    /// Reads the loader (blocks 48-56 to $4000) and jumps to it.
    let boot2Load = Routine(0x5FBB)
    /// A saved game's header (block 102 + 55 × slot): $00-$3F the chip table
    /// ($F008), $40-$43 HELD_OBJECT, GRABBED_OBJECT, HELD_DX, HELD_DY, $44
    /// WORLD_INDEX; a chip's: its 8 bytes of the chip table, then the lab's.
    let saveHeader = Table(0x5C00)
    let menuTitle = Routine(0x6000)
    let menuWithoutTitle = Routine(0x6003)
    /// The copy protection's check (Docs/CopyProtection.md, *Version 2.0*): carry set, passed.
    let menuCopyCheck = Routine(0x6205)
    let menuCopySignature = Table(0x629E)
    let slot6Boot = Routine(0xC600)
    /// The boot ROM's sector read: sector $3D of the track to ($26), then on at $0801.
    let romReadSector = Routine(0xC65C)
    /// The monitor's PREAD (paddle X in Y): the menu looks for a joystick.
    let monitorPRead = Routine(0xFB1E)

    /// The file table's end (the entries up to the last's 6 bytes).
    static let fileTableEnd = 0x51B3
    static let fileTableMD5 = "9bdba5814c18e94dcec72e825c288516"

    /// Bytes 4-255 of the three sides' boot sector (bytes 2 and 3: the side, the side EOR $A5).
    static let bootSectorMD5 = "d72f9aa173befbc0ef020dd5d005e66a"
    /// A storage disk's side number.
    static let storageSide: UInt8 = 0x11

    /// A storage disk's directories: games in block 7, chips in block 8.
    static let gameDirectoryBlock = 7
    static let chipDirectoryBlock = 8
    /// The games on a Disk II's storage disk (A-D), the letters of a name.
    static let gameSlots = 4
    static let nameLength = 15
    /// Game slot `n`'s first block, of 55: $D000-$EFFF (16 blocks), $6000-$94FF
    /// (27), $0B00-$1FFF (11), SAVE_HEADER (1) (GAME_SLOT_FILES).
    static func gameSlot(_ n: Int) -> (bank1: Int, world: Int, code: Int, header: Int) {
        let first = 48 + 55 * n
        return (first, first + 16, first + 43, first + 54)
    }

    /// The side of a v2.0 disk by its boot sector: 0-2 a program side,
    /// `storageSide` a storage disk; nil: not a v2.0 disk.
    static func side(of disk: DiskSectors) -> UInt8? {
        let boot = Array(disk.bootSector(0))
        guard boot[0] == 0x01, boot[1] == 0x2C, boot[3] == boot[2] ^ 0xA5 else { return nil }
        if boot[2] == storageSide { return storageSide }
        return DiskSectors.md5(boot[4...]) == bootSectorMD5 && boot[2] < 3 ? boot[2] : nil
    }

    /// v2.0 when side A's loader has v2.0's file table.
    static func isV20SideA(_ disk: DiskSectors) -> Bool {
        let bytes = disk.read(block: loader.block, length: loader.length)
        let start = address(\.fileTable) - loader.address
        return DiskSectors.md5(bytes[start ..< fileTableEnd - loader.address]) == fileTableMD5
    }
}
