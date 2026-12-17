import Apple2Kit
import Foundation
import MOS6502

/// A world's main loop running as in the game: tick after tick, the original
/// 6502 code with the natives drawing on the native layer, from the state after the world's
/// start-up code (`GameScreen.loop`).  Everything runs: the player by the
/// keys typed (`apple`), robots, circuits and the world's own code.  Run it
/// by CPU cycles (`run(until:)`) and show the page on screen, like the
/// Apple II: a tick takes as long as its work.  The viewer runs each tick at
/// once as the clock reaches it (`finishingTick`), so its page is on screen
/// a tick earlier than the Apple's, and between two pages shows what moved
/// on its way (`inBetween`); the ticks themselves run as they do.
/// Where the world hands back to
/// the loader (`exit`: the menu, the next level, saving...) the loader runs,
/// with a drive (`Machine.drive`, `Loader`), until it starts a world, whose
/// main loop runs on (`loadedWorld`); without one the loop stops there.
///
/// The viewer may look at any room: on arriving at the draw phase, `room`
/// replaces the room the loop chose (the player's), and the loop's room goes
/// back before the page flip, so the rest of the tick sees what the game
/// would.  Looking at the player's room changes nothing; elsewhere, only what
/// the draw phase itself writes differs (the world's own drawing code
/// animates the room it draws).
nonisolated final class GameLoop {
    /// The running world's draw phase; nil while the loader runs (`inLoader`).
    private(set) var phase: DrawPhase?
    private let machine: Machine
    /// The room to draw; nil draws the loop's own room, the player's view.
    var room: Int?
    /// Ticks completed.
    private(set) var ticks = 0
    /// CPU cycles of the last completed tick.
    private(set) var tickCycles: UInt64 = 0
    /// The room on the page on screen (nil until the first flip).
    private(set) var shownRoom: Int?
    /// Page flips so far: a new page on screen.
    private(set) var flips = 0
    /// The machine at the start of the current tick.
    private var tickStart: Machine
    /// The room the draw phase is drawing.
    private var drawing: Int?
    /// The machine where the draw phase started drawing, and where the draw
    /// of the page on screen started.
    private var drawStart: Machine?
    private var shownDrawStart: Machine?
    /// The cycle of the page flip of the page on screen.
    private var flipCycle: UInt64 = 0
    /// The cycle the tick of the page on screen started.
    private var shownTick: UInt64 = 0
    /// The room and draw start of the page before it (`inBetween`).
    private var previousShown: (room: Int?, drawStart: Machine?)?
    /// The last in-between frame: of which page, what it moved, the frame it drew.
    private var lastInBetween: (flips: Int, moves: [Int], frame: PageFrame)?
    /// The clock `run(until:)` runs to (nil: no clock, `runTick`).
    private var clock: UInt64?
    /// How the clicks move to the time they are heard (`takeSpeaker`): from
    /// a cycle on, back by `by` cycles.  A tick's page shown as the tick
    /// starts takes its sounds along; the rest by the cycle.
    private var speakerShifts: [(from: UInt64, by: UInt64)] = [(0, 0)]
    /// The loop's own CURRENT_ROOM while the draw phase draws `room`.
    private var loopRoom: UInt8?
    /// The world's `JMP (RESET_VECTOR)`, back to the loader.
    private var exitJump: Int?
    /// What the world asked the loader for, from its exit until the loader
    /// starts a world.
    private(set) var exit: Exit?
    /// The world handed back to the loader and there is none to run (no
    /// drive, or no program disk in it): the loop stops.
    private(set) var halted = false
    /// The world the loader started last (nil: still the loop's first), and
    /// how many it started.
    private(set) var loadedWorld: WorldDefinition?
    private(set) var worldsLoaded = 0
    /// The draw phase and natives of the world the loader started, from when
    /// it arrives at its main loop (`GameScreen` too puts the natives in there).
    private var nextWorld: (phase: DrawPhase, natives: [Native])?
    /// START_WORLD ran: its jump to WORLD_START starts a world.
    private var startingWorld = false
    /// Each room's last preview (`preview`).
    private var previews: [Int: Preview] = [:]
    /// The Mac's mouse is the game's: a mouse card in (`AppleMouse`), put in
    /// or taken out where a tick of a world starts (`Machine.plugMouse`;
    /// not halfway through READ_INPUT's calls of it), out as the world hands
    /// back to the loader (before it saves the world), in again in the next
    /// world's first tick.
    var mouse = false
    /// The machine keeps the canvas's layers of the pages while a world runs
    /// (`Machine.layers`, `PageLayers`: the texts and the natives' layer),
    /// from the next world's start on, and while the loader runs, its texts
    /// among the texts (`Machine.keepLoaderLayers`).  They change nothing in
    /// memory; the viewer shows layers 2 to 4.
    var keepsLayers = true {
        didSet {
            guard keepsLayers != oldValue else { return }
            if loaderRuns {
                machine.keepLoaderLayers(keepsLayers)
            } else {
                machine.layers = keepsLayers && phase != nil ? PageLayers() : nil
            }
        }
    }
    /// The loader runs: from a world's exit until it starts the next world
    /// (whose start-up code runs without layers, until its main loop).
    private var loaderRuns = false

    /// A room drawn on a copy, and the draw state it started from and left:
    /// what its draw phase wrote besides the page (`drawStateRanges`), as
    /// the byte and what the start of its tick had there.
    private struct Preview {
        typealias State = [(address: Int, value: UInt8, was: UInt8)]
        let tick: Int
        let frame: PageFrame
        let from, left: State
    }

    /// Where a preview's draw state is taken from: memory but the stack, the
    /// hi-res pages and the I/O.
    private static let drawStateRanges = [0x0000 ..< 0x0100, 0x0200 ..< 0x2000, 0x6000 ..< 0xC000, 0xD000 ..< 0x10000]

    /// The world's request to the loader.
    struct Exit: CustomStringConvertible {
        /// MENU_MODE: 1 the menu, 2 the next level, 4 save the game, ...
        let request: UInt8
        /// NEXT_LEVEL: the level (or slot) it asks for.
        let level: UInt8

        var description: String {
            switch request {
            case 1: "back to the menu"
            case 2: "on to the next level (NEXT_LEVEL = \(level))"
            case 3: "to start again"
            case 4: "to save the game"
            case 5: "to load chip \(level)"
            case 6: "to save chip \(level)"
            default: "to the loader (MENU_MODE = \(request), NEXT_LEVEL = \(level))"
            }
        }
    }

    enum Failure: LocalizedError {
        case inLoader
        var errorDescription: String? { "The loader runs: no world to draw." }
    }

    init(machine: Machine, phase: DrawPhase, room: Int?) {
        self.machine = machine
        self.phase = phase
        self.room = room
        machine.apple.cpu.pc = UInt16(phase.loopStart)
        machine.apple.clicks = []
        machine.layers = PageLayers()
        tickStart = machine.copy()
        exitJump = GameLoop.exitJump(in: machine.apple.cpu.mem)
    }

    private static let worldStartEntry = GameSymbols.address(\.worldStart)

    private static func exitJump(in mem: [UInt8]) -> Int? {
        WorldBuilder.find(WorldBuilder.instruction(0x6C, \.resetVector), in: mem, from: 0x0803, to: 0x2000)
    }

    var cycles: UInt64 { machine.apple.cpu.cycles }

    /// Between a world's exit and the next world's start.
    var inLoader: Bool { phase == nil }

    /// The loader's disk drive.
    var drive: DiskDrive? { machine.drive }

    /// The Apple the game runs on: its keyboard, game port and mouse card
    /// are the game's input (`keyDown`, `gamePort`, `moveMouse`...).
    var apple: Apple2Machine { machine.apple }
    /// The layers whose natives draw nowhere (`Machine.discardedLayers`).
    /// At once in the previews too (`previewFrame`).
    var discardedLayers: Set<UInt8> {
        get { machine.discardedLayers }
        set {
            guard newValue != machine.discardedLayers else { return }
            machine.discardedLayers = newValue
            tickStart.discardedLayers = newValue
            previews = [:]
        }
    }
    /// The natives switched off (`Apple2Machine.switchedOff`), at once in
    /// the previews too (`previewFrame`).
    var switchedOff: Set<String> {
        get { machine.apple.switchedOff }
        set {
            guard newValue != machine.apple.switchedOff else { return }
            machine.apple.switchedOff = newValue
            tickStart.apple.switchedOff = newValue
            previews = [:]
        }
    }

    /// In the Innovation Lab: the chip (`ChipSlot.id`, the prototype's
    /// too) wiped at the burner's next tick (`Machine.wipeChip`); nil once done.
    var wipeChip: Int? {
        get { machine.wipeChip }
        set { machine.wipeChip = newValue }
    }

    /// Main RAM as the CPU sees it, and language card bank 1.
    var memory: [UInt8] { machine.apple.cpu.mem }
    var bank1: [UInt8] { machine.bank1 }

    /// Sets byte `index` of chip `chip`'s (0-7) program – a pin's, by its
    /// stored index – to `value`: in the machine, and in the copies the
    /// viewer reads (the tick's start, the draws' starts), so it shows at
    /// once, paused too.  For an input pin with no wire, which keeps it
    /// (CHIP_PINS_UPDATE); a wired one gets its wire's value again next tick.
    func setChipByte(_ chip: Int, _ index: Int, to value: UInt8, pages: Int) {
        let page = Int(machine.apple.cpu.mem[pages + chip]) << 8
        guard (0xD000 ..< 0xF000).contains(page) else { return }
        // Some may be the same machine: the write is the same.
        let copies: [Machine?] = [machine, tickStart, drawStart, shownDrawStart, previousShown?.drawStart]
        for m in copies.compactMap({ $0 }) {
            m.setLanguageCard(page + index, to: value)
        }
    }

    /// The hi-res page on screen.
    func screen() -> HiresScreen { machine.apple.hiresScreen() }

    /// The page on screen with its layers (`PageFrame`).
    func shownFrame() -> PageFrame { machine.shownFrame() }

    /// The loader's letters' cells on the page on screen as CHAR_OUT drew
    /// them, by their offsets in the page (black on the page itself).
    func shownLetterCells() -> [Int: UInt8] { machine.shownLetterCells() }

    /// `room` drawn by the draw phase on `machine` (`DrawPhase.draw`), with
    /// its layers: the machine's copies keep them as it does.
    private func frame(room: Int, on machine: Machine) throws -> PageFrame {
        guard let phase else { throw Failure.inLoader }
        _ = try phase.draw(room: room, on: machine)
        return machine.drawnFrame()
    }

    /// What the speaker played since the last call: the sounds the game
    /// played (`Machine.takeSounds`), and the cycle of every click, in order
    /// ($C030: the game's sounds, the loader's bell, the menu's and the
    /// intro's tunes).
    ///
    /// The clicks come as they are heard (`speakerShifts`): a tick finished
    /// ahead of the clock has its page on screen as it starts, so its sounds
    /// (after the flip) are moved back with it, to the tick's start plus
    /// where in the sound; at most `speakerLag` behind the clock.  So each
    /// tick's sound comes with its page and the sounds of tick after tick
    /// lie as far apart as the ticks start, to the cycle, whenever the
    /// viewer's frames happen to come.  The viewer renders the speaker up to
    /// `speakerTime(clock:)`, which no click taken later lies before.
    func takeSpeaker() -> (sounds: [Sound.Parameters], clicks: [UInt64]) {
        let clicks = (machine.apple.clicks ?? []).map { c in
            let shift = speakerShifts.last { $0.from <= c }?.by ?? 0
            return c - min(shift, c)
        }
        machine.apple.clicks = []
        // The shifts before the machine's cycle but the last are done with.
        let cycle = machine.apple.cpu.cycles
        if let last = speakerShifts.lastIndex(where: { $0.from <= cycle }), last > 0 {
            speakerShifts.removeFirst(last)
        }
        return (machine.takeSounds(), clicks)
    }

    /// How far behind the clock the viewer renders the speaker: a sound may
    /// be moved back to a tick's start that far behind it (`takeSpeaker`).
    static let speakerLag = UInt64(Apple2Machine.clock / 30)

    /// The cycle the speaker is rendered up to at `clock`: no click taken
    /// from here on lies before it.
    static func speakerTime(clock: UInt64) -> UInt64 {
        clock - min(speakerLag, clock)
    }

    /// From `cycle` on, the clicks move back by `by` cycles.
    private func shiftSpeaker(from cycle: UInt64, by: UInt64) {
        if speakerShifts.last?.by != by { speakerShifts.append((cycle, by)) }
    }

    /// How far `run(until:finishingTick:)` runs past the clock to finish a
    /// tick (the longest take about 270,000 cycles), and past the tick's flip.
    private static let runAhead: UInt64 = 500_000
    private static let afterFlip: UInt64 = 10_000

    /// The code of the game's sound player: PLAY_SOUNDS, PLAY_TONE and
    /// PLAY_NOISE (engine main, the same in every world).
    private static let soundCode = [\GameSymbols.playSounds, \.playTone, \.playNoise].flatMap {
        GameSymbols.common[keyPath: $0].code?.ranges ?? []
    }

    /// Runs until the cycle counter reaches `cycles` (or the loop halts).
    /// `finishingTick` then runs the tick under way on to its end, so its
    /// page is on screen as the tick starts rather than as its cycles run
    /// out; the next tick starts once the clock has caught up, so the ticks
    /// keep their pace.  It stops early where the game waits: for a key
    /// (`Machine.waitsForKey`), past `runAhead` cycles (a sound playing), or
    /// `afterFlip` cycles after the tick's page flip (a world's own animation
    /// flipping pages); from there the tick runs by the clock.  The game's
    /// sound player runs on past the flip: the sound comes whole with its
    /// page, not its first clicks with the page and the rest once the clock
    /// has caught up.
    func run(until cycles: UInt64, finishingTick: Bool = false) throws {
        clock = cycles
        while !halted && machine.apple.cpu.cycles < cycles { try step() }
        guard finishingTick else { return }
        let limit = cycles + GameLoop.runAhead
        while !halted, let phase, Int(machine.apple.cpu.pc) != phase.loopStart, machine.apple.cpu.cycles < limit, !machine.waitsForKey,
              flipCycle < tickStart.apple.cpu.cycles || machine.apple.cpu.cycles < flipCycle + GameLoop.afterFlip || playsSound {
            try step()
        }
    }

    /// The game's sound player runs as 6502 code.
    private var playsSound: Bool {
        let pc = Int(machine.apple.cpu.pc)
        return GameLoop.soundCode.contains { $0.contains(pc) }
    }

    /// Runs to the start of the next tick (or the world's exit without a
    /// loader).  A tick waiting for a key (a world's message, the loader)
    /// fails after `maxSteps` instructions (`CPUError.tooManySteps`) and can
    /// go on later.
    func runTick(maxSteps: Int = 20_000_000) throws {
        clock = nil
        let (t, w) = (ticks, worldsLoaded)
        for _ in 0 ..< maxSteps {
            guard !halted else { return }
            try step()
            if ticks != t || worldsLoaded != w { return }
        }
        throw CPU6502.CPUError.tooManySteps(pc: machine.apple.cpu.pc)
    }

    /// `room` drawn by the draw phase from the state at the start of the
    /// current tick, on a copy: what the loop shows once it gets there.  The
    /// draw starts from what the room's preview in an earlier tick drew
    /// where the game left those bytes alone since (`previewStart`): the
    /// robots' scanner, sparks and rainbow, the random numbers, the world's
    /// own animations go on as if the game drew the room tick after tick,
    /// rather than each tick showing the game's frozen values.  Once a tick.
    func preview(room: Int) throws -> HiresScreen {
        try previewFrame(room: room).screen
    }

    /// `preview` with its layers.
    func previewFrame(room: Int) throws -> PageFrame {
        if let last = previews[room], last.tick == ticks { return last.frame }
        let (machine, from) = previewStart(room)
        let frame = try frame(room: room, on: machine)
        let start = tickStart.apple.cpu.mem, end = machine.apple.cpu.mem
        var left: Preview.State = []
        for range in GameLoop.drawStateRanges {
            for a in range where end[a] != start[a] { left.append((a, end[a], start[a])) }
        }
        previews[room] = Preview(tick: ticks, frame: frame, from: from, left: left)
        return frame
    }

    /// A copy of the start of the current tick with `room`'s draw state
    /// where the game hasn't changed those bytes since: what its preview in
    /// an earlier tick left, in this tick what it started from.
    private func previewStart(_ room: Int) -> (machine: Machine, state: Preview.State) {
        let machine = tickStart.copy()
        let last = previews[room]
        let state = (last?.tick == ticks ? last?.from : last?.left)?.filter { machine.apple.cpu.mem[$0.address] == $0.was } ?? []
        for s in state { machine.apple.cpu.mem[s.address] = s.value }
        return (machine, state)
    }

    /// Where the draw phase starts drawing `room`, a copy: the draw of the
    /// page on screen if that shows `room`, else as `preview`.
    private func drawStart(room: Int) -> Machine {
        if room == shownRoom, let shownDrawStart { return shownDrawStart.copy() }
        return previewStart(room).machine
    }

    /// Memory and bank 1 as the draw phase finds them when it draws `room` (`drawStart`).
    func memory(drawing room: Int) -> (memory: [UInt8], bank1: [UInt8]) {
        let machine = drawStart(room: room)
        return (machine.apple.cpu.mem, machine.bank1)
    }

    /// Memory and bank 1 at the start of the current tick, what `preview` draws from.
    var tickStartMemory: (memory: [UInt8], bank1: [UInt8]) {
        (tickStart.apple.cpu.mem, tickStart.bank1)
    }

    /// Every sprite the draw phase draws of `room` from there (`DrawPhase.sprites`).
    func sprites(room: Int) throws -> [DrawnSprite] {
        guard let phase else { throw Failure.inLoader }
        return try phase.sprites(room: room, on: drawStart(room: room))
    }

    /// The most an object or a wire end moves in a tick to be shown on its
    /// way (`inBetween`): the player walks 7 across, 16 up or down.
    private static let maxStep = (x: 8, y: 16)

    /// An in-between frame: the page on screen at the clock's `cycle` into
    /// the tick that drew it, with what moved since the page before (the
    /// objects in the room, wire ends; a step's worth, as the player walks)
    /// that part of the way back where it was, drawn by the draw phase from
    /// where it drew the page.  So the page before turns into this one over
    /// the tick, as the Apple would show them a tick later each.  Nil where it
    /// is the page itself: nothing moved, another room, the tick over.  With
    /// its layers (`frame`).
    func inBetween(at cycle: UInt64) throws -> PageFrame? {
        guard phase != nil, let room = shownRoom, let to = shownDrawStart,
              let previousShown, previousShown.room == room, let from = previousShown.drawStart
        else { return nil }
        let end = tickStart.apple.cpu.cycles > shownTick ? tickStart.apple.cpu.cycles : machine.apple.cpu.cycles
        guard end > shownTick, cycle < end else { return nil }
        let f = Double(max(cycle, shownTick) - shownTick) / Double(end - shownTick)
        let a = from.apple.cpu.mem, b = to.apple.cpu.mem
        var moves: [Int] = []
        // The coordinates at x and y: f of the way from the page before.
        func move(_ x: Int, _ y: Int) {
            let dx = Int(b[x]) - Int(a[x]), dy = Int(b[y]) - Int(a[y])
            guard abs(dx) <= GameLoop.maxStep.x, abs(dy) <= GameLoop.maxStep.y else { return }
            for (address, d) in [(x, dx), (y, dy)] {
                let value = Int(a[address]) + Int((Double(d) * f).rounded())
                if value != b[address] { moves.append(address << 8 | value) }
            }
        }
        let objRoom = GameSymbols.address(\.objRoom), objX = GameSymbols.address(\.objX), objY = GameSymbols.address(\.objY)
        let inRoom = (0 ..< World.objectCount).filter { a[objRoom + $0] == room && b[objRoom + $0] == room }
        for o in inRoom { move(objX + o, objY + o) }
        if let symbols = machine.variant?.symbols {
            let wireTo = symbols.wireTo.address
            let (ax, ay, bx, by) = (symbols.wireAX.address, symbols.wireAY.address, symbols.wireBX.address, symbols.wireBY.address)
            for o in inRoom where a[wireTo + o] != 0 && b[wireTo + o] != 0 {
                move(ax + o, ay + o)
                move(bx + o, by + o)
            }
            // A chip's own wires (its output pins', DRAW_CHIP_WIRE), 8 per chip $E7-$EE.
            if let chips = symbols as? ChipWireSymbols {
                let (cax, cay, cbx, cby) = (chips.chipWireAX.address, chips.chipWireAY.address,
                                            chips.chipWireBX.address, chips.chipWireBY.address)
                for chip in inRoom where (0xE7 ... 0xEE).contains(chip) {
                    for i in (chip - 0xE7) * 8 ..< (chip - 0xE6) * 8 {
                        move(cax + i, cay + i)
                        move(cbx + i, cby + i)
                    }
                }
            }
            // Loose wires (World.looseWire).
            let loose = wireTo + 0x466
            for o in inRoom where (0xD1 ... 0xDF).contains(o) && a[loose + o] != 0 && b[loose + o] != 0 {
                move(loose + 0x0F + o, loose + 0x2D + o)
                move(loose + 0x1E + o, loose + 0x3C + o)
            }
        }
        guard !moves.isEmpty else { return nil }
        if let last = lastInBetween, last.flips == flips, last.moves == moves { return last.frame }
        let machine = to.copy()
        for m in moves { machine.apple.cpu.mem[m >> 8] = UInt8(m & 0xFF) }
        let frame = try frame(room: room, on: machine)
        lastInBetween = (flips, moves, frame)
        return frame
    }

    private func step() throws {
        if let phase, Int(machine.apple.cpu.pc) == phase.loopStart {
            if mouse { machine.plugMouse() } else { machine.unplugMouse() }
        }
        let page2 = machine.apple.video.page2
        try machine.apple.step()
        if machine.apple.video.page2 != page2 {
            previousShown = (shownRoom, shownDrawStart)
            shownRoom = drawing
            shownDrawStart = drawStart
            shownTick = tickStart.apple.cpu.cycles
            flipCycle = machine.apple.cpu.cycles
            flips += 1
            // Ahead of the clock the page is on screen from the tick's start: its sounds with it.
            if let clock, flipCycle > clock {
                let shownAt = max(shownTick, GameLoop.speakerTime(clock: clock))
                shiftSpeaker(from: flipCycle, by: flipCycle - min(shownAt, flipCycle))
            } else {
                shiftSpeaker(from: flipCycle, by: 0)
            }
        }
        let pc = Int(machine.apple.cpu.pc)
        guard let phase else {
            if let next = nextWorld, pc == next.phase.loopStart {
                arrive(next)
            } else if pc == Loader.startWorldEntry(machine.drive?.program.version) {
                startingWorld = true
            } else if startingWorld, pc == GameLoop.worldStartEntry {
                startWorld()
            }
            return
        }
        if pc == exitJump {
            exit = Exit(request: machine.apple.cpu.mem[\.menuMode], level: machine.apple.cpu.mem[\.nextLevel])
            if machine.drive?.trackZero != nil {
                leaveWorld()
            } else {
                halted = true
            }
            return
        }
        switch pc {
        case phase.loopStart:
            restoreRoom()                           // in case the draw phase was left early
            ticks += 1
            tickCycles = machine.apple.cpu.cycles - tickStart.apple.cpu.cycles
            tickStart = machine.copy()
            shiftSpeaker(from: machine.apple.cpu.cycles, by: 0)
        case phase.start:
            if let room {
                loopRoom = machine.apple.cpu.mem[\.currentRoom]
                machine.apple.cpu.mem[\.currentRoom] = UInt8(room)
            }
            drawing = Int(machine.apple.cpu.mem[\.currentRoom])
            drawStart = machine.copy()
        case phase.end:
            restoreRoom()
        default:
            break
        }
    }

    private func restoreRoom() {
        guard let r = loopRoom else { return }
        machine.apple.cpu.mem[\.currentRoom] = r
        loopRoom = nil
    }

    /// The world jumps to the loader (`exit`): from here on the loader runs,
    /// until it starts a world.
    private func leaveWorld() {
        restoreRoom()
        machine.unplugMouse()
        shiftSpeaker(from: machine.apple.cpu.cycles, by: 0)
        phase = nil
        exitJump = nil
        drawing = nil
        drawStart = nil
        shownRoom = nil
        shownDrawStart = nil
        previousShown = nil
        lastInBetween = nil
        // The loader's code lies where the engine's routines were: its own layers.
        loaderRuns = true
        machine.keepLoaderLayers(keepsLayers)
    }

    /// The loader jumps to WORLD_START: the world it loaded starts, its
    /// engine checked as the loader's `CodeCheck` does.  Its start-up code
    /// runs as the loader does, its main loop from `arrive`; a world whose
    /// main loop isn't found runs on that way.
    private func startWorld() {
        startingWorld = false
        loaderRuns = false
        machine.layers = nil
        guard let drive = machine.drive else { return }
        let mem = machine.apple.cpu.mem
        let world = Loader.world(in: mem, disks: drive.program)
        let variant = world.flatMap { w in drive.program.version.map { Variant(engine: w.engine, version: $0) } }
        machine.load(variant: variant)
        machine.stirRandom()
        nextWorld = DrawPhase(in: mem, symbols: variant?.symbols).map { ($0, variant.map { CodeCheck(mem, $0).natives } ?? []) }
        exitJump = GameLoop.exitJump(in: mem)
        exit = nil
        loadedWorld = world
        worldsLoaded += 1
        previews = [:]
        ticks = 0
        tickCycles = 0
    }

    /// The world the loader started arrives at its main loop.
    private func arrive(_ world: (phase: DrawPhase, natives: [Native])) {
        nextWorld = nil
        phase = world.phase
        machine.install(world.natives)
        if keepsLayers { machine.layers = PageLayers() }
        tickStart = machine.copy()
    }
}
