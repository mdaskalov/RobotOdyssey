// Checks v2.0's loader as the app runs it (Loader.install20, DiskDrive,
// GameLoop, WorldBuilder20): the disk's own boot stage 1, boot stage 2,
// loader and menu on the 6502 emulator, with the native boot ROM, Disk II
// driver, copy check and PREAD.
//
// Build and run with loader_check20.sh (compiles this file together with the
// app's sources).  On the three v2.0 sides:
//
//   build:  every world of `Catalog20` built by running the loader's scripts
//           (`WorldBuilder20`) and arriving at its main loop;
//   next:   levels 1-4 run their exit code, the loader (booted again through
//           the reset vector) loads the next level, which must arrive and
//           run; where its memory differs from WorldBuilder20's is listed;
//   menu:   Level 1, Esc Esc: back to the menu, then each world chosen with
//           Space (and RETURN at the save prompt) must start, be the world
//           the menu says and run;
//   save:   Level 1, Esc S: saved on a new storage disk (letter A, a name),
//           back in Level 1; the slot read back (`savedGames`, the loader's
//           restore) must hold the world and bank 1 as they were at the exit;
//   restore: the menu, Robotropolis, O: the saved game restored by the
//           loader, after its first tick, must be WorldBuilder20's saved
//           game after its first (the loader's own bytes left out);
//   texts:  Level 1, Esc S, the save's prompts (a name typed with a
//           correction): each letter CHAR_OUT ($0300) prints is on the
//           texts' layer, its cell black on the page and its glyph kept as
//           drawn; none is left as the Apple's pixels, none with the switch off;
//   new:    Esc S, C on the disk with that game: the new disk holds just
//           the new game, the rest of it a blank storage disk's.
//
// With --png DIR the screens along the way are written there; --only NAME
// runs one scenario (restore and new after save).
import Apple2Kit
import CoreGraphics
import Foundation
import ImageIO
import MOS6502

func hex(_ v: Int) -> String { String(format: "$%04X", v) }

/// Address ranges where `a` and `b` differ, within `range`.
func differences(_ a: [UInt8], _ b: [UInt8], in range: Range<Int>) -> [ClosedRange<Int>] {
    var out: [ClosedRange<Int>] = []
    for i in range where a[i] != b[i] {
        if let last = out.last, i - last.upperBound <= 16 {
            out[out.count - 1] = last.lowerBound ... i
        } else {
            out.append(i ... i)
        }
    }
    return out
}

func keys(_ s: String) -> [UInt8] { s.utf8.map { $0 | 0x80 } }

func describe(_ ranges: [ClosedRange<Int>]) -> String {
    ranges.isEmpty ? "none" : ranges.prefix(12).map { "\(hex($0.lowerBound))-\(hex($0.upperBound))" }.joined(separator: " ")
        + (ranges.count > 12 ? " … (\(ranges.count))" : "")
}

/// A session as the viewer runs one: the world after its start-up, the loader with a drive.
final class Session {
    let machine: Machine
    let loop: GameLoop
    let drive: DiskDrive

    init(_ world: World, disks: DiskSet, storage: DiskSectors? = nil) throws {
        guard let phase = DrawPhase(in: world.mem, symbols: world.symbols) else { throw GameScreen.Failure.noMainLoop }
        machine = Machine(memory: world.mem, bank1: world.bank1, variant: world.codeCheck?.variant)
        machine.stirRandom()
        machine.apple.cpu.sp = 0xFF
        try machine.apple.cpu.call(UInt16(GameSymbols.address(\.worldStart)), stopAt: [UInt16(phase.loopStart)], maxSteps: 2_000_000)
        machine.install(world.codeCheck?.natives ?? [])
        drive = DiskDrive(program: disks, storage: storage, inserted: DiskDrive.Disk(world.side))
        Loader.install(on: machine, drive: drive)
        loop = GameLoop(machine: machine, phase: phase, room: nil)
    }

    func run(_ seconds: Double) throws {
        try loop.run(until: loop.cycles + UInt64(seconds * Apple2Machine.clock))
    }

    /// Types each key once the game has taken the one before and run `pause`
    /// seconds; then runs until `until` holds (or `limit` seconds pass).
    func type(_ keys: [UInt8], pause: Double = 0.5, limit: Double = 60, until: () -> Bool = { false }) throws -> Bool {
        for key in keys {
            try run(pause)
            loop.apple.press(key)
            var waited = 0.0
            while loop.apple.keyboard.latch & 0x80 != 0 && waited < limit {
                try run(0.05)
                waited += 0.05
            }
        }
        var waited = 0.0
        while !until() && waited < limit {
            try run(0.1)
            waited += 0.1
        }
        return until()
    }

    func arrived(_ count: Int = 1) -> Bool { loop.worldsLoaded >= count && !loop.inLoader }
}

let esc: UInt8 = 0x9B, ret: UInt8 = 0x8D, space: UInt8 = 0xA0

@main
struct LoaderCheck20 {
    static var failures = 0
    static var pngDir: URL?

    static func fail(_ s: String) {
        failures += 1
        print("  FAIL " + s)
    }

    static func png(_ session: Session, _ name: String) {
        guard let pngDir, let image = Screen.image(session.loop.screen()),
              let dest = CGImageDestinationCreateWithURL(pngDir.appending(path: name + ".png") as CFURL, "public.png" as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        var args = Array(CommandLine.arguments.dropFirst())
        if let i = args.firstIndex(of: "--png"), i + 1 < args.count {
            pngDir = URL(fileURLWithPath: args[i + 1])
            try FileManager.default.createDirectory(at: pngDir!, withIntermediateDirectories: true)
            args.removeSubrange(i ... i + 1)
        }
        var only: String?
        if let i = args.firstIndex(of: "--only"), i + 1 < args.count {
            only = args[i + 1]
            args.removeSubrange(i ... i + 1)
        }
        guard !args.isEmpty else {
            print("usage: loader_check20 [--png DIR] [--only next|menu|texts|save|restore|new] SIDE_A.dsk SIDE_B.dsk SIDE_C.dsk")
            exit(2)
        }
        var set = DiskSet(version: nil)
        for p in args {
            let d = try DiskSectors(name: (p as NSString).lastPathComponent, data: Data(contentsOf: URL(fileURLWithPath: p)))
            if case .programSide(let side, let version) = d.role {
                set.version = version
                switch side {
                case .a: set.sideA = d
                case .b: set.sideB = d
                case .c: set.sideC = d
                }
            }
        }
        guard set.version == .v2_0 else {
            print("not v2.0 disks")
            exit(2)
        }
        let start = Date()
        let (worlds, errors) = WorldBuilder(disks: set).buildAll()
        print(String(format: "build: %d worlds in %.2f s", worlds.count, Date().timeIntervalSince(start)))
        errors.forEach { fail("build: \($0)") }
        for w in worlds where DrawPhase(in: w.mem, symbols: w.symbols) == nil { print("  \(w.name): no main loop found") }
        func scenario(_ name: String, _ run: () throws -> Void) {
            guard only == nil || only == name || (name == "save" && ["restore", "new"].contains(only)) else { return }
            do { try run() } catch { fail("\(error)") }
        }
        scenario("next") { try checkNextLevels(worlds, set) }
        scenario("menu") { try checkMenu(worlds, set) }
        scenario("texts") { try checkTexts(worlds, set) }
        var storage: DiskSectors?
        scenario("save") { storage = try checkSave(worlds, set) }
        if let storage {
            scenario("restore") { try checkRestore(worlds, set, storage) }
            scenario("new") { try checkNewStorage(worlds, set, storage) }
        }
        print("\(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }

    /// Each level's exit code, then the next level as the loader loads it.
    static func checkNextLevels(_ worlds: [World], _ set: DiskSet) throws {
        for n in 1 ... 4 {
            guard let from = worlds.first(where: { $0.id == "level\(n)" }), let to = worlds.first(where: { $0.id == "level\(n + 1)" })
            else { fail("level \(n) or \(n + 1) not built"); continue }
            print("next: \(from.name) → \(to.name)")
            let session = try Session(from, disks: set)
            guard let entry = WorldBuilder.exitEntry(in: from.mem) else {
                fail("\(from.name): no exit code")
                continue
            }
            session.machine.apple.cpu.pc = UInt16(entry)
            let ok = try session.type([esc], limit: 30) { session.arrived() }
            png(session, "next\(n + 1)")
            guard ok else {
                fail("\(to.name) didn't start (exit \(session.loop.exit?.description ?? "none"), PC \(hex(Int(session.machine.apple.cpu.pc))))")
                continue
            }
            if session.loop.loadedWorld?.id != "level\(n + 1)" {
                fail("the loader started \(session.loop.loadedWorld?.name ?? "an unknown world")")
            }
            let mem = session.loop.memory, built = try Session(to, disks: set).loop.memory
            print("  arrived; differs from WorldBuilder20's after start-up (zero page, stack, screens, loader left out):",
                  describe(differences(mem, built, in: 0x0800 ..< 0x2000) + differences(mem, built, in: 0x6000 ..< 0x10000)))
            let ticks = session.loop.ticks
            try session.run(10)
            print("  \(session.loop.ticks - ticks) ticks in 10 s")
            if session.loop.ticks - ticks < 20 { fail("\(to.name): its main loop doesn't run") }
        }
    }

    /// Level 1, Esc Esc: the menu; each world chosen with Space n times
    /// from Robotropolis (the menu's order, wrapping round to the Preview).
    static func checkMenu(_ worlds: [World], _ set: DiskSet) throws {
        guard let level1 = worlds.first(where: { $0.id == "level1" }) else { return fail("no Level 1") }
        let choices = ["level1", "lab", "anatomy", "wiring", "sensors", "toolkit", "circuits", "teamwork", "chipdesign", "preview"]
        for (n, id) in choices.enumerated() {
            print("menu: \(level1.name), Esc Esc, Space × \(n)")
            let session = try Session(level1, disks: set)
            try session.run(2)
            _ = try session.type([esc, esc], limit: 10) { session.loop.exit != nil }
            try session.run(8)
            if n == 0 { png(session, "menu") }
            let ok = try session.type(Array(repeating: space, count: n) + [ret] + (n <= 1 ? [ret] : []), limit: 60) {
                session.loop.worldsLoaded >= 1 && !session.loop.inLoader
            }
            try session.run(1)
            png(session, "menu-\(id)")
            guard ok else {
                fail("\(id) didn't start (PC \(hex(Int(session.machine.apple.cpu.pc))), drive \(String(describing: session.drive.inserted)))")
                continue
            }
            if session.loop.loadedWorld?.id != id { fail("the loader started \(session.loop.loadedWorld?.name ?? "an unknown world"), not \(id)") }
            guard let world = worlds.first(where: { $0.id == id }), DrawPhase(in: world.mem, symbols: world.symbols) != nil else { continue }
            let built = try Session(world, disks: set).loop.memory
            print("  \(session.loop.loadedWorld?.name ?? "?") arrived; differs from WorldBuilder20's after start-up:",
                  describe(differences(session.loop.memory, built, in: 0x0800 ..< 0x2000) + differences(session.loop.memory, built, in: 0x6000 ..< 0x10000)))
            let ticks = session.loop.ticks
            try session.run(5)
            if session.loop.ticks - ticks < 10 { fail("\(id): its main loop doesn't run") }
        }
    }

    /// Level 1, Esc S: saved on a new storage disk (RETURN), slot A, a name;
    /// back in Level 1 (RETURN for side A).  The slot read back
    /// (`savedGames`) must hold the world as it was at the exit.
    static func checkSave(_ worlds: [World], _ set: DiskSet) throws -> DiskSectors? {
        guard let level1 = worlds.first(where: { $0.id == "level1" }) else { fail("no Level 1"); return nil }
        print("save: \(level1.name), Esc S")
        let session = try Session(level1, disks: set)
        try session.run(2)
        _ = try session.type([esc, keys("S")[0]], limit: 10) { session.loop.exit != nil }
        let atExit = session.loop.memory, bank1AtExit = session.loop.bank1
        png(session, "save1")
        _ = try session.type([ret], limit: 5) { false }
        png(session, "save2")
        _ = try session.type(keys("A"), limit: 3) { false }
        png(session, "save3")
        _ = try session.type(keys("LOADER CHECK") + [ret], limit: 5) { false }
        png(session, "save4")
        let ok = try session.type([ret], limit: 30) { session.arrived() }
        png(session, "save5")
        let units = (0xE0 ..< 0xE3).map { String(format: "%02X", session.loop.memory[$0]) }
        if units != ["60", "60", "00"] { fail("units \(units)") }
        guard ok else {
            fail("not back in Level 1 (PC \(hex(Int(session.machine.apple.cpu.pc))))")
            return nil
        }
        guard let disk = session.drive.takeWritten().first else {
            fail("nothing written")
            return nil
        }
        if disk.role != .storage20 { fail("\(disk.name) is no v2.0 storage disk") }
        let games = WorldBuilder(disks: set).savedGames(on: disk)
        print("  saved:", games.map(\.name), "on", disk.name)
        guard let game = games.first, games.count == 1 else {
            fail("expected one saved game")
            return disk
        }
        if game.name != "LOADER CHECK (Level 1)" { fail("name \(game.name)") }
        let ranges = differences(game.mem, atExit, in: 0x6000 ..< 0x9500)
        print("  saved world differs from the world at the exit: \(describe(ranges))")
        for r in ranges.prefix(4) {
            print("   ", hex(r.lowerBound), Array(game.mem[r]).map { String(format: "%02X", $0) }.joined(separator: " "), "vs",
                  Array(atExit[r]).map { String(format: "%02X", $0) }.joined(separator: " "))
        }
        if !ranges.isEmpty { fail("the saved world differs") }
        // Bank 1 (the chips 0-3) as it was, not the engine's bank 2: the
        // save reads it write-protected (BIT $C088).
        if game.bank1 != bank1AtExit { fail("the saved bank 1 differs") }
        return disk
    }

    /// The saved game restored from the menu: Robotropolis (RETURN), O, the
    /// storage disk (RETURN), letter A, the program disk (RETURN); compared
    /// after its first tick with WorldBuilder20's saved game after its
    /// first, started with the random generator where the restore found it.
    static func checkRestore(_ worlds: [World], _ set: DiskSet, _ storage: DiskSectors) throws {
        guard let level1 = worlds.first(where: { $0.id == "level1" }) else { return fail("no Level 1") }
        print("restore: the menu, Robotropolis, O, A")
        let session = try Session(level1, disks: set, storage: storage)
        var random: (UInt8, UInt8) = (0, 0)
        session.machine.hook(GameSymbols.address(\.worldStart)) { m in
            random = (m.apple.cpu.mem[\.randomLow], m.apple.cpu.mem[\.randomHigh])
            return false
        }
        try session.run(2)
        _ = try session.type([esc, esc], limit: 10) { session.loop.exit != nil }
        try session.run(8)
        _ = try session.type([ret], limit: 3) { false }
        png(session, "restore1")
        _ = try session.type(keys("O"), limit: 3) { false }
        png(session, "restore2")
        _ = try session.type([ret], limit: 3) { false }
        png(session, "restore3")
        _ = try session.type(keys("A"), limit: 5) { false }
        png(session, "restore4")
        try session.run(0.5)
        session.loop.apple.press(ret)
        var steps = 0
        while session.loop.worldsLoaded == 0 || session.loop.inLoader || session.loop.ticks == 0 {
            do { try session.loop.runTick(maxSteps: 100_000) } catch CPU6502.CPUError.tooManySteps {}
            steps += 1
            if steps > 1000 { break }
        }
        png(session, "restore5")
        guard session.arrived() else {
            return fail("the game wasn't restored (PC \(hex(Int(session.machine.apple.cpu.pc))))")
        }
        if session.loop.loadedWorld?.id != "level1" { fail("the loader started \(session.loop.loadedWorld?.name ?? "an unknown world")") }
        guard let game = WorldBuilder(disks: set).savedGames(on: storage).first else { return fail("no saved game") }
        var mem = game.mem
        mem[\.randomLow] = random.0
        mem[\.randomHigh] = random.1
        let built = try Session(game.with(mem: mem, bank1: game.bank1), disks: set)
        try built.loop.runTick()
        let restored = session.loop.memory
        let ranges = differences(restored, built.loop.memory, in: 0x0800 ..< 0x2000) + differences(restored, built.loop.memory, in: 0x6000 ..< 0x10000)
        print("  \(session.loop.loadedWorld?.name ?? "?") restored, tick \(session.loop.ticks); differs from WorldBuilder20's saved game:")
        for r in ranges.prefix(20) {
            print("   ", hex(r.lowerBound), Array(restored[r]).prefix(24).map { String(format: "%02X", $0) }.joined(separator: " "), "vs",
                  Array(built.loop.memory[r]).prefix(24).map { String(format: "%02X", $0) }.joined(separator: " "))
        }
        if session.loop.bank1 != built.loop.bank1 { fail("bank 1 differs") }
        // The menu's leftovers below $0803 (the boot sector at $0800) and COPY_PROTECTION_OK's low bits.
        let loaders = [0x0800, 0x9C4E]
        if ranges.contains(where: { r in !loaders.contains { r.contains($0) } }) { fail("the restored game differs") }
    }

    /// Level 1, Esc S, C (a new storage disk in place of the one with a
    /// game), RETURN at the warning, A, a name: the disk holds just the new
    /// game, the rest of it a blank storage disk's.
    static func checkNewStorage(_ worlds: [World], _ set: DiskSet, _ storage: DiskSectors) throws {
        guard let level1 = worlds.first(where: { $0.id == "level1" }) else { return fail("no Level 1") }
        print("new: \(level1.name), Esc S, C")
        let session = try Session(level1, disks: set, storage: storage)
        try session.run(2)
        _ = try session.type([esc, keys("S")[0]], limit: 10) { session.loop.exit != nil }
        _ = try session.type(keys("C"), limit: 3) { false }
        png(session, "new1")
        _ = try session.type([ret], limit: 5) { false }
        png(session, "new2")
        let ok = try session.type(keys("A") + keys("NEW DISK") + [ret, ret], limit: 30) { session.arrived() }
        guard ok else {
            return fail("not back in Level 1 (PC \(hex(Int(session.machine.apple.cpu.pc))))")
        }
        guard let disk = session.drive.takeWritten().first else { return fail("nothing written") }
        let games = WorldBuilder(disks: set).savedGames(on: disk)
        print("  saved:", games.map(\.name), "on", disk.name)
        if games.map(\.name) != ["NEW DISK (Level 1)"] { fail("expected just the new game") }
        // The disk outside the directory and slot A is a blank storage disk's.
        let blank = DiskDrive.blankStorage20(from: set.sideA!)
        let slot = Loader20Symbols.gameSlot(0)
        let blocks = (0 ..< DiskSectors.blocks).filter { n in
            n != Loader20Symbols.gameDirectoryBlock && !(slot.bank1 ... slot.header).contains(n)
                && DiskSectors.offsets(block: n).contains { o in blank[o ..< o + 256] != disk.data[o ..< o + 256] }
        }
        if !blocks.isEmpty { fail("blocks \(blocks) differ from a blank storage disk's") }
    }

    /// The loader's texts on the texts' layer along the save's prompts, and none with CHAR_OUT switched off.
    static func checkTexts(_ worlds: [World], _ set: DiskSet) throws {
        guard let level1 = worlds.first(where: { $0.id == "level1" }) else { return fail("no Level 1") }
        print("texts: \(level1.name), Esc S, CHAR_OUT's letters on the texts' layer")
        for off in [false, true] {
            let session = try Session(level1, disks: set)
            if off { session.loop.apple.switchedOff = [Loader.charOutName] }
            try session.run(2)
            var screens: [(String, Int)] = []
            func look(_ name: String) {
                screens.append((name, loaderTexts(session, name, off: off)))
                png(session, "texts-\(name)\(off ? "-off" : "")")
            }
            _ = try session.type([esc, keys("S")[0]], limit: 10) { session.loop.exit != nil }
            _ = try session.type([], limit: 3) { false }
            look("prompt")
            _ = try session.type([ret], limit: 5) { false }
            look("directory")
            _ = try session.type(keys("A"), limit: 3) { false }
            look("name")
            _ = try session.type(keys("LOADEX") + [0x88] + keys("R"), limit: 2) { false }
            look("typed")
            print("  CHAR_OUT \(off ? "off" : "on"):", screens.map { "\($0.0) \($0.1)" }.joined(separator: ", "), "letters")
            if !off && screens.contains(where: { $0.1 == 0 }) { fail("a screen without letters on the texts' layer") }
        }
    }

    /// Checks the loader's screen against its layers; returns the letters on the texts' layer.
    static func loaderTexts(_ session: Session, _ name: String, off: Bool) -> Int {
        let frame = session.loop.shownFrame()
        let page = frame.screen.bytes, kept = session.loop.shownLetterCells()
        let mem = session.loop.memory
        // CHAR_FONT: $0500 + (code − $20) × 8; $2F, $3F … $7F at $04C8, $04D0 … $04F0.
        func glyph(_ code: UInt8) -> [UInt8] {
            let c = Int(code & 0x7F)
            let at = c & 0x0F == 0x0F ? 0x04B8 + (c & 0x70) / 2 : Loader20Symbols.address(\.charFont) + 8 * (c - 0x20)
            return Array(mem[at ..< at + 8])
        }
        func cell(_ bytes: [UInt8], column: Int, top: Int) -> [UInt8] { (0 ..< 8).map { bytes[(top + $0) * 40 + column] } }
        var inLetters = Set<Int>()
        var letters = 0
        for text in frame.texts {
            for l in text.letters {
                letters += 1
                let column = l.x / 7, top = 191 - l.y - 7
                if (0 ..< 8).compactMap({ kept[HiresScreen.lineOffset[top + $0] + column] }) != glyph(l.code) {
                    fail("\(name): \(DrawnText.character(l.code)) at column \(column), line \(top): its cell as drawn isn't its glyph: \((0 ..< 8).compactMap({ kept[HiresScreen.lineOffset[top + $0] + column] })) vs \(glyph(l.code))")
                }
                if cell(page, column: column, top: top).contains(where: { $0 != 0 }) {
                    fail("\(name): \(DrawnText.character(l.code)) at column \(column), line \(top): not blank on the page")
                }
                for i in 0 ..< 8 { inLetters.insert((top + i) * 40 + column) }
            }
        }
        // Every glyph on CHAR_OUT's grid (rows of 8 lines) is a letter on the texts' layer.
        for row in 0 ..< 24 {
            for column in 0 ..< 40 where !inLetters.contains(row * 8 * 40 + column) {
                let c = cell(page, column: column, top: row * 8)
                if !off, c.contains(where: { $0 != 0 }), let code = (0xA1 ... 0xFF).first(where: { glyph(UInt8($0)) == c }) {
                    fail("\(name): \(DrawnText.character(UInt8(code))) at column \(column), row \(row) left as the Apple's pixels")
                }
            }
        }
        if off && letters > 0 { fail("\(name): \(letters) letters on the texts' layer with CHAR_OUT switched off") }
        return letters
    }
}
