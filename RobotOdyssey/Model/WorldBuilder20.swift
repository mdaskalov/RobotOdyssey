import Apple2Kit
import Foundation
import MOS6502

/// Builds v2.0's worlds by running its loader (`Catalog20`): side A boots
/// to the loader (`Loader.install20`'s natives, the disks in a `DiskDrive`),
/// then each world the menu starts is loaded by the loader's own code from
/// START_CHOSEN_WORLD (WORLD_INDEX set) to WORLD_START: its side, its
/// script, its chips, as on the Apple.  Levels 2-5 start from the level
/// before as its exit code leaves it (`WorldBuilder.runExitCode`), by the
/// loader's next-level script.  The copy protection passed, as v1's worlds.
nonisolated struct WorldBuilder20 {
    let disks: DiskSet

    enum Failure: LocalizedError {
        case noSideA
        case loaderFailed(String, UInt16)
        var errorDescription: String? {
            switch self {
            case .noSideA: "Side A of v2.0 is needed: its loader loads every world."
            case .loaderFailed(let w, let pc): String(format: "%@: the loader stopped at $%04X.", w, pc)
            }
        }
    }

    func buildAll(idPrefix: String = "") -> (worlds: [World], errors: [String]) {
        let loader: Machine
        do { loader = try bootToLoader() } catch { return ([], [error.localizedDescription]) }
        var worlds: [World] = []
        var errors: [String] = []
        var levels: [String: Machine] = [:]
        for (def, index) in Catalog20.worlds where disks.disk(def.side) != nil {
            do {
                let machine: Machine
                if let base = def.base {
                    guard let before = levels[base] else { continue }
                    machine = try nextLevel(index, after: before, loader: loader, name: def.name)
                } else {
                    machine = try start(index, loader: loader, name: def.name)
                }
                if def.kind == .level { levels[def.id] = machine }
                var mem = machine.apple.cpu.mem
                WorldBuilder20.passCopyProtection(&mem)
                let variant = Variant(engine: def.engine, version: .v2_0)
                worlds.append(World(id: idPrefix + def.id, name: def.name, kind: def.kind, side: def.side, mem: mem,
                                    bank1: machine.bank1, engine: def.engine, version: .v2_0,
                                    codeCheck: Catalog20.ownEngine.contains(def.id) ? nil : CodeCheck(mem, variant)))
            } catch {
                errors.append("\(def.name): \(error.localizedDescription)")
            }
        }
        return (worlds, errors)
    }

    /// A machine with the drive and the loader's natives.
    private func machine(memory: [UInt8], bank1: [UInt8], storage: DiskImage? = nil) -> Machine {
        let m = Machine(memory: memory, bank1: bank1, variant: nil)
        Loader.install(on: m, drive: DiskDrive(program: disks, storage: storage, inserted: .sideA))
        return m
    }

    // MARK: saved games

    /// The saved games on a v2.0 storage disk, each as the loader restores
    /// it from the menu (Robotropolis or the lab, O, the slot's letter): side
    /// A booted, the storage disk in the drive, TEXT_INIT (as MENU_CHOICE),
    /// then from RESTORE_SLOT with CHOSEN_SLOT to WORLD_START; RETURN where
    /// the loader asks for the program disk.  A slot is a game where its directory entry is used
    /// (SLOTS_USED: a letter past the space) and its header's WORLD_INDEX
    /// is a level's (0-4) or the lab's (5).  Docs/DiskLayout.md, *Version 2.0*.
    func savedGames(on storage: DiskImage) -> [World] {
        guard let loader = try? bootToLoader() else { return [] }
        let directory = storage.read(block: Loader20Symbols.gameDirectoryBlock, length: 512)
        var games: [World] = []
        for slot in 0 ..< Loader20Symbols.gameSlots {
            let entry = directory[18 * slot ..< 18 * slot + Loader20Symbols.nameLength]
            guard entry.contains(where: { $0 >= 0xA1 }) else { continue }
            let header = storage.read(block: Loader20Symbols.gameSlot(slot).header, length: 512)
            let index = Int(header[0x44])
            guard index <= 5, index < 5 || disks.sideB != nil,
                  let machine = try? restore(slot, index: index, from: storage, loader: loader),
                  let def = Loader.world(in: machine.apple.cpu.mem, disks: disks)
            else { continue }
            var mem = machine.apple.cpu.mem
            WorldBuilder20.passCopyProtection(&mem)
            let name = String(decoding: entry.map { $0 & 0x7F }, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet.whitespaces.union(.controlCharacters))
            let level = def.name.components(separatedBy: " – ").first ?? def.name
            games.append(World(id: "\(storage.name)#\(slot)",
                               name: "\(name.isEmpty ? "Slot \(slot + 1)" : name) (\(level))",
                               kind: .savedGame, side: def.side, mem: mem, bank1: machine.bank1, engine: def.engine,
                               version: .v2_0, codeCheck: CodeCheck(mem, Variant(engine: def.engine, version: .v2_0))))
        }
        return games
    }

    /// Game `slot` restored by the loader, for the menu's Robotropolis (a
    /// level's game, `index` 0-4) or the lab (5).
    private func restore(_ slot: Int, index: Int, from storage: DiskImage, loader: Machine) throws -> Machine {
        let m = machine(memory: loader.apple.cpu.mem, bank1: loader.bank1, storage: storage)
        m.drive?.insert(.storage)
        let cpu = m.apple.cpu
        cpu.mem[GameSymbols.address(\.worldIndex)] = index == 5 ? 5 : 0
        cpu.mem[Loader20Symbols.address(\.chosenSlot)] = UInt8(slot)
        cpu.mem[Loader20Symbols.address(\.wantedSide)] = Loader20Symbols.storageSide
        cpu.mem[Loader20Symbols.address(\.menuCheckResult)] = 0x80
        // RETURN at the prompt for the program disk (AWAIT_SIDE puts it in).
        m.hook(Loader20Symbols.address(\.waitReturn)) { m in
            m.apple.cpu.a = 0x8D
            m.apple.cpu.p &= ~CPU6502.Flag.carry
            m.apple.cpu.returnFromSubroutine()
            return true
        }
        // As MENU_CHOICE does: TEXT_INIT (its prompts' page), then on.
        let back = Loader20Symbols.address(\.restoreSlot) - 1
        cpu.mem[0x1FF] = UInt8(back >> 8)
        cpu.mem[0x1FE] = UInt8(back & 0xFF)
        cpu.sp = 0xFD
        cpu.pc = UInt16(Loader20Symbols.address(\.textInit))
        try run(m, to: GameSymbols.address(\.worldStart), name: "slot \(slot + 1)",
                failing: [Loader20Symbols.address(\.notASavedGame)])
        return m
    }

    /// Side A booted, the CPU at LOADER_START ($4000).
    private func bootToLoader() throws -> Machine {
        guard disks.sideA != nil else { throw Failure.noSideA }
        let m = machine(memory: [UInt8](repeating: 0, count: 0x10000), bank1: [UInt8](repeating: 0, count: 0x1000))
        m.apple.cpu.pc = UInt16(Loader20Symbols.address(\.slot6Boot))
        try run(m, to: Loader20Symbols.address(\.loaderStart), name: "boot")
        return m
    }

    /// The world of WORLD_INDEX `index` as the loader starts it after the
    /// menu: from START_CHOSEN_WORLD to WORLD_START.
    private func start(_ index: Int, loader: Machine, name: String) throws -> Machine {
        let m = loader.copy()
        let cpu = m.apple.cpu
        cpu.mem[GameSymbols.address(\.worldIndex)] = UInt8(index)
        cpu.mem[Loader20Symbols.address(\.menuCheckResult)] = 0x80
        cpu.sp = 0xFF
        cpu.pc = UInt16(Loader20Symbols.address(\.startChosenWorld))
        try run(m, to: GameSymbols.address(\.worldStart), name: name)
        return m
    }

    /// Level `index` (1-4: levels 2-5) as the loader loads it when the level
    /// before (`before`, at WORLD_START) hands back: that level's exit code
    /// run, then from NEXT_LEVEL_REQUEST with NEXT_LEVEL = `index`; the
    /// loader's memory (zero page to the text page, $4000-$5FFF) as booted.
    private func nextLevel(_ index: Int, after before: Machine, loader: Machine, name: String) throws -> Machine {
        var mem = before.apple.cpu.mem
        try WorldBuilder.runExitCode(&mem, worldName: name)
        let booted = loader.apple.cpu.mem
        mem.replaceSubrange(0x0000 ..< 0x0800, with: booted[0x0000 ..< 0x0800])
        mem.replaceSubrange(0x4000 ..< 0x6000, with: booted[0x4000 ..< 0x6000])
        let m = machine(memory: mem, bank1: before.bank1)
        let cpu = m.apple.cpu
        cpu.mem[GameSymbols.address(\.nextLevel)] = UInt8(index)
        cpu.mem[GameSymbols.address(\.worldIndex)] = UInt8(index)
        cpu.mem[Loader20Symbols.address(\.menuCheckResult)] = 0x80
        cpu.sp = 0xFF
        cpu.pc = UInt16(Loader20Symbols.address(\.nextLevelRequest))
        try run(m, to: GameSymbols.address(\.worldStart), name: name)
        return m
    }

    /// Runs `m` until PC is `address`; the loader's way back to the menu
    /// (a disk error), `failing` or too long a run fails.
    private func run(_ m: Machine, to address: Int, name: String, failing: [Int] = []) throws {
        let stops = Set(([Loader20Symbols.address(\.toMenu)] + failing).map(UInt16.init))
        let cpu = m.apple.cpu
        for _ in 0 ..< 20_000_000 {
            if cpu.pc == UInt16(address) { return }
            if stops.contains(cpu.pc) { throw Failure.loaderFailed(name, cpu.pc) }
            try m.apple.step()
        }
        throw Failure.loaderFailed(name, cpu.pc)
    }

    /// What the menu leaves for a world when its copy check passed
    /// (MENU_CHECK_RESULT, COPY_PROTECTION_OK: $80); v2.0 has no boot check,
    /// and its boot sector set the reset vector ($C600).
    static func passCopyProtection(_ mem: inout [UInt8]) {
        mem[Loader20Symbols.address(\.menuCheckResult)] = 0x80
        mem[\.copyProtectionOK] = 0x80
    }
}
