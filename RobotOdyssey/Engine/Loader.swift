import Apple2Kit
import Foundation
import MOS6502

/// The loader as the app runs it.  A world hands back to the loader by
/// rebooting (`JMP (RESET_VECTOR)` to the disk controller's boot ROM); the
/// disk in the drive boots, and boot stage 2, the loader on track 1 and the
/// menu run as original 6502 code (LoaderSymbols): on to the next level, the
/// menu and its worlds, saving and restoring games, loading and saving chips.
/// Natives stand in for what the app has no hardware for: the boot ROM and
/// boot stage 1 (`boot`), RWTS on a `DiskDrive` (`rwts`), the copy
/// protection's two nibble checks, which pass as on an original disk, and the
/// disk swaps: where the loader waits for a disk (AWAIT_SIDE), the drive takes
/// it.  One skips: Robotropolis' intro, unless switched off
/// (`Apple2Machine.switchedOff`, `skipIntro`): then it plays as on the Apple.
/// And the menu program's drawing runs as Swift (`menuNatives`, MenuDrawing).
/// `GameLoop` follows the loader into the world it starts.
/// Docs/Loader.md.
nonisolated enum Loader {
    /// The name of the native that steps over the intro: PLAY_INTRO.
    static let skipIntro = LoaderSymbols.name(of: \.playIntro)

    /// Puts the loader's natives on `machine`, with `drive` (v2.0's: `install20`).
    static func install(on machine: Machine, drive: DiskDrive) {
        machine.drive = drive
        if drive.program.version == .v2_0 { return install20(on: machine) }
        machine.hook(LoaderSymbols.address(\.slot6Boot), boot)
        machine.hook(LoaderSymbols.address(\.rwts), rwts)
        // The checks read the drive's nibbles; they find the signature, as on an original disk.
        machine.hook(LoaderSymbols.address(\.bootCopyCheck)) { m in
            m.apple.cpu.p |= CPU6502.Flag.carry
            m.apple.cpu.pc = UInt16(LoaderSymbols.address(\.bootCopyDone))
            return true
        }
        machine.hook(LoaderSymbols.address(\.menuCopyCheck)) { m in
            m.apple.cpu.p |= CPU6502.Flag.carry
            m.apple.cpu.returnFromSubroutine()
            return true
        }
        // Robotropolis' intro: stepped over, as a key press ends it at once.
        machine.hook(LoaderSymbols.address(\.playIntro), name: skipIntro) { m in
            m.apple.cpu.pc = UInt16(LoaderSymbols.address(\.playIntro) + 3)
            return true
        }
        // The disk asked for goes in before the loader reads which it is.
        machine.hook(LoaderSymbols.address(\.awaitSide)) { m in
            if let disk = DiskDrive.Disk(rawValue: Int(m.apple.cpu.mem[LoaderSymbols.address(\.wantedSide)])) {
                m.drive?.insert(disk)
            }
            return false
        }
        installMenuNatives(on: machine)
    }

    /// The boot ROM and boot stage 1 (DOS 3.3's, track 0 sector 0): sector 0
    /// to $0800, sectors 1-15 to BOOT2 ($4F00-$5DFF), then BOOT2_ENTRY with X
    /// the slot × 16.  Boot 1 also calls the monitor's SETKBD, SETVID and,
    /// past the display switches, SETWND (the loader's CHAR_OUT keeps to its
    /// window); it leaves the display alone.  A storage disk in the drive
    /// asks for the program disk: the drive takes a program side.
    static func boot(_ m: Machine) -> Bool {
        guard let drive = m.drive else { return false }
        if drive.inserted == .storage {
            _ = drive.insert(.sideA) || drive.insert(.sideB)
        }
        guard let track = drive.trackZero, drive.inserted != .storage else { return false }
        let cpu = m.apple.cpu
        cpu.mem.replaceSubrange(0x0800 ..< 0x0900, with: track[0 ..< 0x100])
        let boot2 = LoaderSymbols.address(\.boot2)
        cpu.mem.replaceSubrange(boot2 ..< boot2 + 0xF00, with: track[0x100 ..< 0x1000])
        let monitor: [(Int, UInt8)] = [
            (0x36, 0xF0), (0x37, 0xFD), (0x38, 0x1B), (0x39, 0xFD),     // CSW, KSW: COUT1, KEYIN
            (0x20, 0x00), (0x21, 0x28), (0x22, 0x00), (0x23, 0x18),     // the window: 40 × 24
            (0x25, 0x17), (0x28, 0xD0), (0x29, 0x07),                   // CV and BASL/BASH: the last line
            (0x2B, 0x60),                                               // the boot slot × 16
        ]
        for (address, value) in monitor { cpu.mem[address] = value }
        cpu.x = 0x60
        cpu.pc = UInt16(LoaderSymbols.address(\.boot2Entry))
        return true
    }

    // MARK: v2.0

    /// v2.0's natives (Loader20Symbols): the boot ROM's entry and its sector
    /// read (boot stage 1 is the disk's own and runs), boot stage 2's slot
    /// scan (`scanSlots`), the Disk II driver (`blockDriver`) and formatter
    /// (`format20`), the menu's
    /// copy check (passes), the monitor's PREAD for the menu (`pread`), the
    /// disk the loader waits for (AWAIT_SIDE), and the intro, stepped over as in v1.
    static func install20(on machine: Machine) {
        machine.hook(Loader20Symbols.address(\.slot6Boot), boot20)
        machine.hook(Loader20Symbols.address(\.romReadSector), readSector20)
        machine.hook(Loader20Symbols.address(\.boot2Scan), scanSlots)
        machine.hook(Loader20Symbols.address(\.diskDriver), blockDriver)
        machine.hook(Loader20Symbols.address(\.formatter), format20)
        machine.hook(Loader20Symbols.address(\.menuCopyCheck)) { m in
            m.apple.cpu.p |= CPU6502.Flag.carry
            m.apple.cpu.returnFromSubroutine()
            return true
        }
        machine.hook(Loader20Symbols.address(\.monitorPRead), pread)
        machine.hook(Loader20Symbols.address(\.playIntro), name: skipIntro) { m in
            m.apple.cpu.pc = UInt16(Loader20Symbols.address(\.playIntro) + 3)
            return true
        }
        machine.hook(Loader20Symbols.address(\.awaitSide)) { m in
            if let disk = DiskDrive.Disk(side20: m.apple.cpu.mem[Loader20Symbols.address(\.wantedSide)]) {
                m.drive?.insert(disk)
            }
            return false
        }
    }

    /// The boot ROM ($C600): track 0's physical sector 0 to $0800, then the
    /// boot sector's code with X the slot × 16, $26/$27 the next page, $3D
    /// the next sector.  A storage disk in the drive: the drive takes side A.
    static func boot20(_ m: Machine) -> Bool {
        guard let drive = m.drive else { return false }
        if drive.inserted == .storage { _ = drive.insert(.sideA) }
        guard let track = drive.trackZero, drive.inserted != .storage else { return false }
        let cpu = m.apple.cpu
        cpu.mem.replaceSubrange(0x0800 ..< 0x0900, with: sector(0, of: track))
        for (address, value) in [(0x26, 0x00), (0x27, 0x09), (0x3D, 0x01), (0x2B, 0x60), (0x41, 0x00)] {
            cpu.mem[address] = UInt8(value)
        }
        cpu.x = 0x60
        cpu.pc = UInt16(Loader20Symbols.address(\.boot1))
        return true
    }

    /// The boot ROM's sector read ($C65C): physical sector $3D of track 0 to
    /// ($26), $27 and $3D up, again while $3D is below the boot sector's
    /// count ($0800), then the boot sector's code with X the slot × 16.
    static func readSector20(_ m: Machine) -> Bool {
        guard let track = m.drive?.trackZero else { return false }
        let cpu = m.apple.cpu
        repeat {
            let a = Int(cpu.mem[0x26]) | Int(cpu.mem[0x27]) << 8
            cpu.mem.replaceSubrange(a ..< a + 256, with: sector(Int(cpu.mem[0x3D]), of: track))
            cpu.mem[0x27] &+= 1
            cpu.mem[0x3D] &+= 1
        } while cpu.mem[0x3D] < cpu.mem[0x0800]
        cpu.x = cpu.mem[0x2B]
        cpu.pc = UInt16(Loader20Symbols.address(\.boot1))
        return true
    }

    /// Boot stage 2's slot scan (BOOT2_SCAN $5F00) as it ends on an Apple
    /// with the drive's Disk II in slot 6 and no other card: the units the
    /// boot unit (A), slot 6 drive 1 (the Disk II's ROM signature; the
    /// storage disk is read through this second entry, unit index $11), not
    /// drive 2 (no disk spins in it), then BOOT2_LOAD.  The app's machine
    /// has no Disk II ROM for the scan to find.
    static func scanSlots(_ m: Machine) -> Bool {
        let cpu = m.apple.cpu
        let units = Loader20Symbols.address(\.units)
        cpu.mem[units] = cpu.a
        cpu.mem[units + 1] = 0x60
        cpu.mem[units + 2] = 0
        cpu.mem[Loader20Symbols.address(\.unitCount)] = 2
        // The scan's own bytes as it leaves them, after slot 1.
        for (address, value) in [(0x06, 0x00), (0x07, 0xC1), (0x08, 0x01), (0x09, 0x10)] { cpu.mem[address] = UInt8(value) }
        cpu.mem[Loader20Symbols.address(\.boot2Scan) + 0x4C] = 0xC1
        cpu.x = 0
        cpu.pc = UInt16(Loader20Symbols.address(\.boot2Load))
        return true
    }

    private static func sector(_ physical: Int, of track: [UInt8]) -> ArraySlice<UInt8> {
        let offset = DiskSectors.offset(track: 0, physical: physical)
        return track[offset ..< offset + 256]
    }

    /// The ProDOS Disk II driver ($52C8): status (0), read (1), write (2) or
    /// format (3) of the block in BLOCK_NUMBER to/from BLOCK_BUFFER on the
    /// drive's disk at once; returns as the driver does, A the error ($27
    /// I/O error, $28 no drive 2, $2B write-protected, $2F no disk) with
    /// the carry set, else A 0 and the carry clear.  The drive is slot 6
    /// drive 1: another unit is an I/O error, drive 2 none.  Formatting
    /// (the save prompt's C, NEW_STORAGE_DISK) formats the storage disk, as
    /// v1's RWTS does: the app's blank disk is its storage disk.
    static func blockDriver(_ m: Machine) -> Bool {
        guard let drive = m.drive else { return false }
        let cpu = m.apple.cpu
        let number = Loader20Symbols.address(\.blockNumber), bufferAt = Loader20Symbols.address(\.blockBuffer)
        let block = Int(cpu.mem[number]) | Int(cpu.mem[number + 1]) << 8
        let buffer = Int(cpu.mem[bufferAt]) | Int(cpu.mem[bufferAt + 1]) << 8
        var error: UInt8 = 0
        let unit = cpu.mem[Loader20Symbols.address(\.blockUnit)]
        if unit & 0x80 != 0 {
            error = 0x28
        } else if unit & 0x70 != 0x60 {
            error = 0x27
        } else {
            switch cpu.mem[Loader20Symbols.address(\.blockCommand)] {
            case 0:
                error = drive.inserted == nil ? 0x2F : 0
            case 1:
                if buffer <= 0xFE00, let bytes = drive.read(block: block) {
                    cpu.mem.replaceSubrange(buffer ..< buffer + 512, with: bytes)
                } else {
                    error = drive.inserted == nil ? 0x2F : 0x27
                }
            case 2:
                error = buffer <= 0xFE00 ? drive.write(block: block, bytes: Array(cpu.mem[buffer ..< buffer + 512])) : 0x27
            case 3:
                error = drive.format() == 0 ? 0 : 0x27
            default:
                error = 0x27
            }
        }
        cpu.a = error
        if error == 0 { cpu.p &= ~CPU6502.Flag.carry } else { cpu.p |= CPU6502.Flag.carry }
        cpu.p = cpu.p & ~(CPU6502.Flag.zero | CPU6502.Flag.negative) | (error == 0 ? CPU6502.Flag.zero : 0) | (error & 0x80)
        cpu.returnFromSubroutine()
        return true
    }

    /// The Disk II formatter ($5A00, where the loader loaded it): formats
    /// the disk of unit A at once, as the driver's command 3 (`blockDriver`):
    /// the storage disk.  Returns as the formatter does: A 0 and the carry
    /// clear, else A the error ($27 I/O error: another unit, drive 2) and
    /// the carry set.
    static func format20(_ m: Machine) -> Bool {
        let cpu = m.apple.cpu
        let at = Loader20Symbols.address(\.formatter)
        guard let drive = m.drive, cpu.mem[at ..< at + 3].elementsEqual([0x08, 0x78, 0x20]) else { return false }
        let error: UInt8 = cpu.a & 0xF0 != 0x60 ? 0x27 : drive.format() == 0 ? 0 : 0x27
        cpu.a = error
        if error == 0 { cpu.p &= ~CPU6502.Flag.carry } else { cpu.p |= CPU6502.Flag.carry }
        cpu.p = cpu.p & ~(CPU6502.Flag.zero | CPU6502.Flag.negative) | (error == 0 ? CPU6502.Flag.zero : 0)
        cpu.returnFromSubroutine()
        return true
    }

    /// The monitor's PREAD ($FB1E) where the menu calls it: paddle X's count
    /// in Y from the game port, to the cycle as the monitor's loop counts
    /// (11 cycles a count, 255 at most).  Elsewhere the engine's own code
    /// at $FB1E runs.
    static func pread(_ m: Machine) -> Bool {
        let cpu = m.apple.cpu
        let sp = Int(cpu.sp)
        let back = (Int(cpu.mem[0x100 + (sp + 1) & 0xFF]) | Int(cpu.mem[0x100 + (sp + 2) & 0xFF]) << 8) + 1
        let menu = Loader20Symbols.address(\.menuTitle)
        guard (menu ..< menu + 0x300).contains(back) else { return false }
        _ = cpu.ioRead(0xC070)                              // LDA $C070
        cpu.cycles += 4 + 2 + 4                             // LDY #0, NOP NOP
        var y: UInt8 = 0
        while true {
            let value = cpu.ioRead(0xC064 + UInt16(cpu.x & 3))
            cpu.cycles += 4 + 2                             // LDA $C064,X / BPL
            if value & 0x80 == 0 { cpu.cycles += 1; break }
            y &+= 1
            cpu.cycles += 2 + 3                             // INY / BNE
            if y == 0 { y = 0xFF; cpu.cycles += 2 - 1; break }      // DEY
        }
        cpu.y = y
        cpu.returnFromSubroutine()
        return true
    }

    // MARK: v1

    /// RWTS ($5A00, DOS 3.3's; the IOB at A:Y, RWTS_IOB): seeks (0), reads
    /// (1), writes (2) or formats (4) on the drive's disk at once, and returns
    /// as RWTS does: the IOB's return code ($10 write-protected, $40 drive
    /// error) and the carry set on an error.
    static func rwts(_ m: Machine) -> Bool {
        guard let drive = m.drive else { return false }
        let cpu = m.apple.cpu
        let iob = Int(cpu.a) << 8 | Int(cpu.y)
        let track = Int(cpu.mem[iob + 4]), sector = Int(cpu.mem[iob + 5])
        let buffer = Int(cpu.mem[iob + 8]) | Int(cpu.mem[iob + 9]) << 8
        let sectorOK = track < 35 && sector < 16 && buffer <= 0xFF00
        var error: UInt8 = 0
        switch cpu.mem[iob + 12] {
        case 1:
            if sectorOK, let bytes = drive.read(track: track, sector: sector) {
                cpu.mem.replaceSubrange(buffer ..< buffer + 256, with: bytes)
            } else {
                error = DiskDrive.driveError
            }
        case 2:
            error = sectorOK ? drive.write(track: track, sector: sector, bytes: Array(cpu.mem[buffer ..< buffer + 256])) : DiskDrive.driveError
        case 4:
            error = drive.format()
        default:
            break
        }
        cpu.mem[iob + 13] = error
        if error == 0 { cpu.p &= ~CPU6502.Flag.carry } else { cpu.p |= CPU6502.Flag.carry }
        cpu.returnFromSubroutine()
        return true
    }

    /// Where every world the loader starts goes through, before its jump to
    /// WORLD_START (`GameLoop`): v1's START_WORLD, v2.0's.
    static func startWorldEntry(_ version: Version?) -> Int {
        version == .v2_0 ? Loader20Symbols.address(\.startWorld) : LoaderSymbols.address(\.startWorld)
    }

    /// The world whose code is at WORLD_START, as the loader loaded it from
    /// `disks` (v2.0: by WORLD_INDEX, the levels by their code).
    static func world(in mem: [UInt8], disks: DiskSet) -> WorldDefinition? {
        let start = GameSymbols.address(\.worldStart)
        if disks.version == .v2_0 {
            let index = Int(mem[GameSymbols.address(\.worldIndex)])
            if index >= 5 { return Catalog20.worlds.first { $0.index == index }?.def }
            return Catalog20.worlds.lazy.map(\.def).first { def in
                guard def.kind == .level, let code = def.code.first, let bytes = disks.read(code) else { return false }
                return mem[start ..< start + bytes.count].elementsEqual(bytes)
            }
        }
        return GameCatalog.worlds.first { def in
            guard let code = def.code.first(where: { $0.address == start }), let bytes = disks.read(code) else { return false }
            return mem[start ..< start + bytes.count].elementsEqual(bytes)
        }
    }
}
