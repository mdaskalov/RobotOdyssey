import Apple2Kit
import Foundation
import MOS6502

/// The Apple IIe as Robot Odyssey uses it, running the original code from the
/// disks: Apple2Kit's `Apple2` without ROMs (`apple`: 64K of main RAM, the
/// language card's RAM with its two $D000 banks, the soft switches, the
/// speaker, the keyboard, the game port, the mouse card in slot 4), with
/// the natives that draw on the native layer (`install`, `Native`) and the
/// loader's hooks (`hook`, `Loader`).  Every engine routine runs as the
/// original 6502 code: memory, registers and cycles are the original's.
nonisolated final class Machine {
    /// The world's engine and version; nil: an unknown version, no natives.
    /// Another world's when the loader starts one (`load(variant:)`).
    private(set) var variant: Variant?
    /// The Apple: its CPU, memory, switches and speaker.  The game's code
    /// lives in the language card's RAM (no ROMs: the card is always read
    /// and written, $C080-$C08F pick its $D000 bank); it lies in
    /// `apple.cpu.mem` with main RAM, the $D000 bank selected at $D000.
    let apple: Apple2Machine
    /// The sounds the game played (PLAY_TONE and PLAY_NOISE called) and
    /// nobody has taken yet (`takeSounds`).
    private var sounds: [Sound.Parameters] = []
    /// What the mouse card took over as it went in (`plugMouse`); nil: it is out.
    var beforeMouse: AppleMouse.Before?
    /// The cycles of the last two reads of the keyboard ($C000) that found no
    /// key (0: none since one was found).
    private var emptyKeyReads: (UInt64, UInt64) = (0, 0)
    // The natives and hooks are Apple2Kit's natives and hooks on `apple`,
    // each native's by its name: switched off by it (`apple.switchedOff`),
    // the original code draws on the page as ever.  A switch counts from
    // the next call.

    /// The hooks `install` put in: the natives' and the sound observers'.
    private var installed: [HookID] = []
    /// The Chips pane's Wipe asked: the chip (`ChipSlot.id`: 0-7, or
    /// `ChipSlot.prototypeID`) the Innovation Lab's burner's next tick
    /// wipes (`ReverseBurn`), then nil.  A copy doesn't have it.
    var wipeChip: Int?
    /// The hooks of `hook`, one an address.
    private var hookIDs: [UInt16: HookID] = [:]
    /// While the layers are kept: the observers of where a page's drawing
    /// starts, and the loader's CHAR_OUT native (`followLayers`).
    private var layerHooks: [HookID] = []
    /// The observer of `onDrawSprite`.
    private var spriteHook: HookID?
    /// The disk drive the loader reads and writes; nil: no loader, a world
    /// that hands back to it stops (`GameLoop.halted`).
    var drive: DiskDrive?
    /// Called where DRAW_SPRITE starts, with the machine there, when set
    /// (`DrawPhase.sprites`): every sprite, drawn by the native or not.
    var onDrawSprite: ((Machine) -> Void)? {
        didSet {
            if let spriteHook { apple.removeHook(spriteHook) }
            spriteHook = onDrawSprite == nil ? nil : apple.addObserver(at: UInt16(GameSymbols.address(\.drawSprite))) { apple in
                guard let m = apple.host as? Machine else { return }
                m.onDrawSprite?(m)
            }
        }
    }
    /// The canvas's layers of the pages (`PageLayers`: the texts and the
    /// natives' layer), while a world runs (`GameLoop`); nil: none kept, the
    /// canvas shows the pages, the natives' code draws on them.  The code's
    /// drawing on them isn't in memory's pages; nothing else changes.
    var layers: PageLayers? {
        get { pageLayers }
        set {
            pageLayers = newValue
            followsLoader = false
            followLayers()
        }
    }
    private var pageLayers: PageLayers?
    /// The layers follow the loader's drawing (`keepLoaderLayers`), not the engine's.
    private var followsLoader = false
    /// The loader's CHAR_OUT draws a letter's cell (`followLayers`): not a
    /// write into a letter's cell.
    private var drawsLetter = false
    /// The layers (not 0) whose natives draw nowhere (`.discard`): hidden on
    /// the canvas (`ViewerModel.hiddenLayers`), the page keeps what is under
    /// their drawing.  Their code runs as ever, reading back what it wrote;
    /// only the pages differ.  From the next call.
    var discardedLayers: Set<UInt8> = []

    /// A machine with `memory` (64K: main RAM, and at $D000-$FFFF the
    /// language card's bank 2 and $E000-$FFFF; $C000-$CFFF left out) and the
    /// card's `bank1`, bank 2 selected, the CPU's registers clear.
    convenience init(memory: [UInt8], bank1: [UInt8], variant: Variant?) {
        let apple = Apple2Machine(model: .apple2e, rom: nil, diskROM: nil)
        apple.load(memory: memory, languageCard: bank1 + memory[0xD000 ..< 0x10000])
        let cpu = apple.cpu
        (cpu.a, cpu.x, cpu.y, cpu.sp, cpu.p, cpu.pc, cpu.cycles) = (0, 0, 0, 0xFF, CPU6502.Flag.unused | CPU6502.Flag.interrupt, 0, 0)
        self.init(apple: apple, variant: variant)
    }

    private init(apple: Apple2Machine, variant: Variant?) {
        self.variant = variant
        self.apple = apple
        apple.cpu.stopsAtBRK = true             // no ROM behind the vector: the code went astray
        apple.ioHook = { [unowned self] a, write, _ in
            if a == 0xC000 && !write { keyboardRead() }
            return nil
        }
        apple.host = self
        apple.hiddenLayers = PageLayers.macDrawn        // the Mac draws the texts and the wires
        apple.seeThroughLayers = [PageLayers.wires]     // a wire leaves what it crosses whole
        apple.mouseReportsClickOnce = true          // the game's (`AppleMouse.swift`)
    }

    /// Bank 1 of the language card as it is now, wherever it is mapped.
    var bank1: [UInt8] { Array(apple.languageCardRAM[0 ..< 0x1000]) }

    /// `count` bytes from `address` on as the CPU reads them now: at
    /// $D000-$FFFF the language card's selected bank even where its RAM isn't
    /// in `cpu.mem` (SAVE_GAME_WRITE's `BIT $C088`, bank 1 write-protected,
    /// leaves a stale copy of bank 2 there).  What a disk write takes.
    func cpuView(_ address: Int, count: Int) -> [UInt8] {
        (address ..< address + count).map { apple.peek(UInt16($0)) }
    }

    /// Writes `bytes` from `address` on as the CPU's stores would: at
    /// $D000-$FFFF into the language card's selected bank while it writes
    /// RAM (v1's RESTORE_GAME reads bank 1 with `BIT $C089` twice: ROM read,
    /// RAM written, the card not in `cpu.mem`), nowhere while it doesn't.
    /// What a disk read puts in memory.
    func cpuStore(_ bytes: [UInt8], at address: Int) {
        let low = min(bytes.count, max(0, 0xD000 - address))
        apple.cpu.mem.replaceSubrange(address ..< address + low, with: bytes[0 ..< low])
        guard low < bytes.count, apple.switches.languageCardWritesRAM else { return }
        var card = apple.languageCardRAM
        let bank1 = apple.languageCardBank == 1
        for i in low ..< bytes.count {
            let a = address + i
            card[a >= 0xE000 ? a - 0xC000 : a - (bank1 ? 0xD000 : 0xC000)] = bytes[i]
        }
        apple.load(memory: apple.cpu.mem, languageCard: card)
    }

    /// Writes `value` in the language card's RAM at `address`: $D000-$DFFF
    /// in bank 1 (where the chips 0-3 are), $E000-$FFFF; the switches stay.
    func setLanguageCard(_ address: Int, to value: UInt8) {
        precondition((0xD000 ..< 0x10000).contains(address), "the language card's $D000-$FFFF")
        var card = apple.languageCardRAM
        card[address < 0xE000 ? address - 0xD000 : address - 0xC000] = value
        apple.load(memory: apple.cpu.mem, languageCard: card)
    }

    /// An independent machine in the same state: memory, banks, registers, soft switches, devices, natives and layers.
    func copy() -> Machine {
        let m = Machine(apple: apple.copy(), variant: variant)      // the hooks with it
        m.beforeMouse = beforeMouse
        m.installed = installed
        m.hookIDs = hookIDs
        m.layerHooks = layerHooks
        m.spriteHook = spriteHook                                   // `onDrawSprite` isn't copied
        m.drive = drive
        m.discardedLayers = discardedLayers
        m.pageLayers = layers?.copy()
        m.followsLoader = followsLoader
        if followsLoader { m.followLoaderWrites() }
        return m
    }

    /// The code waits for a key: it reads the keyboard again and again and
    /// finds none (`GameLoop.run` doesn't run ahead of the clock there).
    var waitsForKey: Bool {
        let (previous, last) = emptyKeyReads
        return previous != 0 && last - previous < 256 && apple.cpu.cycles - last < 256
    }

    /// The code reads the keyboard ($C000, `apple`'s `ioHook`, before the
    /// Apple answers): noted for `waitsForKey`.
    private func keyboardRead() {
        let cycles = apple.cpu.cycles
        emptyKeyReads = apple.readKeyboard(at: cycles) & 0x80 == 0 ? (emptyKeyReads.1, cycles) : (0, 0)
    }

    // MARK: natives

    /// Installs `natives` (the world's `CodeCheck` chose them) as Apple2Kit
    /// natives: each, by its name, where its routine is called while the
    /// layers are kept, puts a text on them, its code's pixels on the
    /// hidden texts' layer, or
    /// draws its code on the sprites' layer (`Native.Drawing`), on the page
    /// the engine draws on; in v2.0's lab worlds BURN_BUTTON (reverse
    /// burning) and BURN_FLASH (`ReverseBurn`), with the end of the prototype's flashes and
    /// its wipe on the burner's tick; and observers of
    /// the sounds the game plays (`takeSounds`).  A native is at each of its
    /// entries (`Native.entries`).  Returns them with their entry points.
    @discardableResult
    func install(_ natives: [Native]) -> [(native: Native, entry: UInt16)] {
        guard variant != nil else { return [] }
        for native in natives {
            for entry in native.entries {
                installed.append(apple.addNative(at: entry, name: native.name, onJump: native.onJump) { call in
                    // Inside a native's drawing the code draws where it draws.
                    guard !call.machine.drawsOnLayer, let m = call.machine.host as? Machine, let layers = m.layers
                    else { return call.run() ?? 0 }
                    let page = m.drawnPage
                    switch native.drawing {
                    case .text(let draw):
                        draw(call.cpu, layers, page)
                        return call.run(into: m.target(PageLayers.textLayer)) ?? 0
                    case .layer:
                        return call.run(into: m.target(PageLayers.sprites)) ?? 0
                    case .wires:
                        m.wiresPage = page
                        defer { m.wiresPage = nil }
                        return call.run(into: m.target(PageLayers.wires)) ?? 0
                    }
                })
            }
        }
        // A wire native's lines: each wire's HORIZONTAL_LINE (its VERTICAL_LINE follows).
        if natives.contains(where: { if case .wires = $0.drawing { true } else { false } }) {
            installed.append(apple.addObserver(at: UInt16(GameSymbols.address(\.horizontalLine))) { apple in
                guard let m = apple.host as? Machine, let page = m.wiresPage, let layers = m.layers else { return }
                layers.add(Machine.wire(apple.cpu.mem), page: page)
            })
        }
        // The Innovation Lab's burner builds a chip's circuit in an empty prototype.
        if variant == ReverseBurn.variant { installed += ReverseBurn.install(on: apple) }
        // A sound: its kind by its generator (PLAY_SOUNDS has rotated the
        // slot's flags by then; the wrapping noise, which no world plays,
        // counts as noise), the rest from the queue's slot (SOUND_QUEUE).
        for (generator, kind) in [(\GameSymbols.playTone, Sound.Kind.tone), (\.playNoise, .noise)] {
            installed.append(apple.addObserver(at: UInt16(GameSymbols.address(generator))) { apple in
                guard let m = apple.host as? Machine else { return }
                let mem = apple.cpu.mem, slot = Int(mem[\.soundQueue] & 7)
                m.sounds.append(Sound.Parameters(kind: kind, length: mem[\.soundLengths, slot],
                                                 sweep: mem[\.soundSweeps, slot], pitch: mem[\.soundPitches, slot]))
            })
        }
        return natives.map { ($0, $0.entry) }
    }

    /// The page a wire native draws on, while it runs (`install`).
    private var wiresPage: Int?

    /// The wire whose lines the line routines are about to draw, from
    /// their parameters (LINE_COLOUR, A = (LINE_X1, LINE_Y1), B = (LINE_X2,
    /// LINE_Y2), clamped as the routines clamp them), each end leaving its
    /// pin (`PinDirection`) in the current room.
    private static func wire(_ mem: [UInt8]) -> DrawnWire {
        func x(_ v: UInt8) -> Int { v < 0x8B ? Int(v) : (v < 0xCF ? 0x8A : 0) }
        func y(_ v: UInt8) -> Int { v < 0xC0 ? Int(v) : (v < 0xDF ? 0xBF : 0) }
        let a = DrawnWire.Point(x: x(mem[\.lineX1]), y: y(mem[\.lineY1]))
        let b = DrawnWire.Point(x: x(mem[\.lineX2]), y: y(mem[\.lineY2]))
        let room = Int(mem[\.currentRoom]), colour = Int(mem[\.lineColour])
        let from = PinDirection.pin(x: a.x, y: a.y, toward: b.x, room: room, in: mem)
        let to = PinDirection.pin(x: b.x, y: b.y, toward: a.x, room: room, in: mem)
        var wire = DrawnWire(a: a, from: from.direction, b: b, to: to.direction,
                             colour: colour, patternEven: mem[\.colourPattern0, colour], patternOdd: mem[\.colourPattern1, colour])
        wire.fromChip = from.chip
        wire.toChip = to.chip
        return wire
    }

    /// Where a native of `layer` draws: there, or nowhere (`discardedLayers`).
    private func target(_ layer: UInt8) -> DrawTarget {
        discardedLayers.contains(layer) ? .discard : .layer(layer)
    }

    /// Takes the natives out, for the engine of another world, in `variant`
    /// (`install` puts in those its code check allows).
    func load(variant: Variant?) {
        for hook in installed { apple.removeHook(hook) }
        installed = []
        self.variant = variant
    }

    /// The sounds played since the last call, in order.
    func takeSounds() -> [Sound.Parameters] {
        defer { sounds = [] }
        return sounds
    }

    /// Puts in a hook at `address` (in place of one there): run where the
    /// CPU gets there, before the instruction; true: it set the CPU up to go
    /// on (PC and all), false: the instruction runs.  One with a `name` can
    /// be switched off (`apple.switchedOff`).
    func hook(_ address: Int, name: String? = nil, _ run: @escaping (Machine) -> Bool) {
        let a = UInt16(address)
        if let old = hookIDs[a] { apple.removeHook(old) }
        hookIDs[a] = apple.addHook(at: a, name: name) { apple in
            guard let m = apple.host as? Machine else { return false }
            return run(m)
        }
    }

    /// Puts in a native for the routine at `address` (in place of a hook or
    /// native there): where a JSR calls it, `run` decides what the call does
    /// (Apple2Kit's `addNative`; without `call.run()` the routine's code is
    /// left out), and returns the cycles it takes.  One with a `name` can be
    /// switched off (`apple.switchedOff`).
    func native(_ address: Int, name: String? = nil, _ run: @escaping (Machine, NativeCall) -> UInt64) {
        let a = UInt16(address)
        if let old = hookIDs[a] { apple.removeHook(old) }
        hookIDs[a] = apple.addNative(at: a, name: name) { call in
            guard let m = call.machine.host as? Machine else { return call.run() ?? 0 }
            return run(m, call)
        }
    }

    /// The random generator (RANDOM, a shift register) never leaves 0, and
    /// Level 4 waits for a usable number.  On the Apple the monitor's
    /// keyboard wait has stirred these bytes by the time a world starts.
    func stirRandom() {
        if apple.cpu.mem[\.randomLow] == 0 && apple.cpu.mem[\.randomHigh] == 0 {
            apple.cpu.mem[\.randomLow] = 0x5A
            apple.cpu.mem[\.randomHigh] = 0xA5
        }
    }

    // MARK: the hi-res pages

    /// The page on screen with its layers (`PageFrame`).
    func shownFrame() -> PageFrame {
        frame(page: apple.video.page2 ? 1 : 0, screen: apple.hiresScreen())
    }

    /// The loader's letters' cells on the page on screen as CHAR_OUT drew
    /// them (`PageLayers.letterCellBytes`).
    func shownLetterCells() -> [Int: UInt8] {
        layers?.letterCellBytes(page: apple.video.page2 ? 1 : 0) ?? [:]
    }

    /// The page the engine draws on with its layers: what a draw phase drew.
    func drawnFrame() -> PageFrame {
        frame(page: drawnPage, screen: drawnScreen())
    }

    private func frame(page p: Int, screen: HiresScreen) -> PageFrame {
        PageFrame(screen: screen, texts: layers?.texts[p] ?? [], wires: layers?.wires(page: p) ?? [])
    }

    /// `page`'s drawing starts again: its texts emptied, its bytes layer 0's.
    private func clearLayers(page: Int) {
        layers?.clear(page: page)
        apple.clearLayers(page2: page == 1)
    }

    /// Keeps the canvas's layers of the pages while the loader runs (`keep`;
    /// else none), following the loader's drawing: its texts (CHAR_OUT) on
    /// the texts, owning their cells (`PageLayers.textsOwnCells`), page 1's
    /// emptied where CLEAR_SCREEN clears it (`Loader.charOutLetter`).
    func keepLoaderLayers(_ keep: Bool) {
        pageLayers = keep ? PageLayers(textsOwnCells: true) : nil
        followsLoader = keep
        followLayers()
    }

    /// The page the engine draws on (LINE_HIGH_TABLE's), 0 or 1.
    private var drawnPage: Int {
        PageLayers.page(lineHigh: apple.cpu.mem[apple.cpu.mem[\.lineHighTable]])
    }

    /// Where a page's drawing starts: DRAW_ROOM_TILES.
    private static let drawRoomTiles = UInt16(GameSymbols.address(\.drawRoomTiles))

    /// The layers came or went: while they are kept, an observer where a
    /// page's drawing starts (DRAW_ROOM_TILES).  The loader's
    /// (`keepLoaderLayers`): where CLEAR_SCREEN clears page 1, the native
    /// CHAR_OUT by its name, and the code's writes into its letters' cells.
    private func followLayers() {
        apple.onPageWrite = nil
        for hook in layerHooks { apple.removeHook(hook) }
        layerHooks = []
        guard layers != nil else { return }
        if followsLoader {
            // v1's CHAR_OUT ($4F06) or v2.0's ($0300).
            let v20 = drive?.program.version == .v2_0
            let letterOf: (CPU6502) -> (letter: DrawnText.Letter, page: Int)? = { cpu in
                v20 ? Loader.charOutLetter20(cpu) : Loader.charOutLetter(cpu)
            }
            layerHooks.append(apple.addObserver(at: v20 ? Loader.clearScreenEntry20 : Loader.clearScreenEntry) { apple in
                (apple.host as? Machine)?.clearLayers(page: 0)
            })
            // The letter among the texts: the code draws its cell on the page (not
            // a write into a letter's cell), which then keeps it black, the
            // cell's bytes kept for `written`.
            layerHooks.append(apple.addNative(at: v20 ? Loader.charOutEntry20 : Loader.charOutEntry, name: Loader.charOutName) { call in
                guard !call.machine.drawsOnLayer, let m = call.machine.host as? Machine, let layers = m.layers,
                      let (letter, page) = letterOf(call.cpu)
                else { return call.run() ?? 0 }
                m.drawsLetter = true
                defer { m.drawsLetter = false }
                guard let cycles = call.run() else { return 0 }
                let base = 0x2000 + page * PageLayers.pageSize, cpu = call.cpu
                for offset in layers.add(letter: letter, page: page, cell: { cpu.mem[base + $0] }) { cpu.mem[base + offset] = 0 }
                return cycles
            })
            followLoaderWrites()
            return
        }
        layerHooks.append(apple.addObserver(at: Machine.drawRoomTiles) { apple in
            guard let m = apple.host as? Machine else { return }
            m.clearLayers(page: m.drawnPage)
        })
    }

    /// The loader's letters own their cells: the code writing into one
    /// takes the letter off the texts, the rest of its cell back on the page
    /// as the code drew it.
    private func followLoaderWrites() {
        apple.onPageWrite = { [unowned self] address in
            guard !drawsLetter, let layers else { return }
            let page = address >= 0x4000 ? 1 : 0, base = 0x2000 + page * PageLayers.pageSize
            for (offset, byte) in layers.written(page: page, offset: address - base) {
                apple.cpu.mem[base + offset] = byte
            }
        }
    }

    /// The page the engine is drawing on, read through its line tables
    /// (LINE_LOW_TABLE, LINE_HIGH_TABLE), top line first.
    func drawnScreen() -> HiresScreen {
        var screen = HiresScreen()
        let mem = apple.cpu.mem
        let high = mem[\.lineHighTable]
        for line in 0 ..< HiresScreen.height {
            let y = 191 - line
            let address = Int(mem[\.lineLowTable, y]) | Int(mem[high + y]) << 8
            screen.bytes.replaceSubrange(line * 40 ..< line * 40 + 40, with: mem[address ..< address + 40])
            for x in 0 ..< 40 {
                screen.layers[line * 40 + x] = apple.layer(at: address + x)
                screen.hidden[line * 40 + x] = apple.hiddenDots(at: address + x)
                screen.restored[line * 40 + x] = apple.restoredBits(at: address + x)
                screen.passed[line * 40 + x] = apple.passedDots(at: address + x)
            }
        }
        return screen
    }
}

/// Where a world's main loop draws: after it sets the current room to the
/// player's and asks whether the player looks out of a robot
/// (`LDA OBJ_ROOM / STA CURRENT_ROOM / JSR PLAYER_IN_ROBOT`), up to
/// `JSR FLIP_PAGE`.  In between come the engine's drawing routines and the
/// world's own (sprites of its puzzles, code rooms...).  Robotropolis
/// Preview's player never enters a robot: its draw starts with
/// `JSR DRAW_ROOM_TILES`; and its main loop is a subroutine, the tick its
/// demo engine calls (`Preview20Symbols.tick`).
nonisolated struct DrawPhase {
    let start: Int
    let end: Int
    /// First instruction of the main loop (where the start-up code arrives),
    /// the Preview's tick: each tick starts there.
    let loopStart: Int

    /// The draw phase of the world in `mem`, whose engine `symbols` names
    /// (nil: an unknown version's, which has a main loop of its own).
    init?(in mem: [UInt8], symbols: (any EngineSymbols)?) {
        let setRoom = WorldBuilder.instruction(0xAD, \.objRoom) + WorldBuilder.instruction(0x8D, \.currentRoom) + [0x20]
        guard let set = WorldBuilder.find(setRoom, in: mem, from: 0x0803, to: 0x2000),
              let flip = WorldBuilder.find(WorldBuilder.instruction(0x20, \.flipPage), in: mem, from: set, to: 0x2000)
        else { return nil }
        let drawsTiles = Array(mem[set + 6 ..< set + 9]) == WorldBuilder.instruction(0x20, \.drawRoomTiles)
        start = drawsTiles ? set + 6 : set + 9
        end = flip
        if let preview = symbols as? Preview20Symbols {
            guard preview.tick.address < set else { return nil }
            loopStart = preview.tick.address
            return
        }
        // The loop ends with a JMP back to its start, a little after the flip.
        func target(_ a: Int) -> Int { Int(mem[a + 1]) | Int(mem[a + 2]) << 8 }
        guard let jmp = (flip ..< flip + 0x40).first(where: { (a: Int) -> Bool in
            mem[a] == 0x4C && target(a) < set && target(a) >= 0x0800
        }) else { return nil }
        loopStart = target(jmp)
    }

    /// The stack pointer the draw phase runs with (`draw`).
    private static let stack = 0xF0

    /// Runs the draw phase for `room` on `machine`, a world between two ticks,
    /// and returns the page drawn.
    func draw(room: Int, on machine: Machine) throws -> HiresScreen {
        machine.apple.cpu.mem[\.currentRoom] = UInt8(room)
        machine.apple.cpu.sp = UInt8(DrawPhase.stack)
        // A world's own loop (e.g. Level 5's transporter) may flip pages itself: stop there too.
        let flipPage = UInt16(GameSymbols.address(\.flipPage))
        try machine.apple.call(UInt16(start), stopAt: [UInt16(end), flipPage], maxSteps: 3_000_000)
        return machine.drawnScreen()
    }

    /// Runs the draw phase for `room` like `draw`, and returns every sprite
    /// DRAW_SPRITE drew, in order.
    func sprites(room: Int, on machine: Machine) throws -> [DrawnSprite] {
        var sprites: [DrawnSprite] = []
        // `draw` calls the draw phase like JSR (the sentinel takes 2 bytes),
        // so the return address of each of its JSRs is at the bottom.
        let frame = 0x100 + DrawPhase.stack - 3
        machine.onDrawSprite = { [start, end] m in
            let mem = m.apple.cpu.mem
            let jsr = (Int(mem[frame]) | Int(mem[frame + 1]) << 8) - 2
            let routine = (start ..< end).contains(jsr) && mem[jsr] == 0x20 ? Int(mem[jsr + 1]) | Int(mem[jsr + 2]) << 8 : nil
            sprites.append(DrawnSprite(mem, routine: routine))
        }
        defer { machine.onDrawSprite = nil }
        _ = try draw(room: room, on: machine)
        return sprites
    }
}

/// A sprite the draw phase drew: DRAW_SPRITE's parameters where it starts.
nonisolated struct DrawnSprite {
    /// SPRITE_POINTER, and the 16 rows there as drawn (row 0 at the bottom).
    let address: Int
    let rows: [UInt8]
    /// DRAW_X and DRAW_Y, in object coordinates (y from the bottom).
    let x, y: Int
    /// PATTERN_EVEN and PATTERN_ODD.
    let patterns: (even: UInt8, odd: UInt8)
    /// The colour with these patterns (COLOUR_PATTERN0/1), if one has them.
    let colour: Int?
    /// The draw phase's routine that drew it (the main loop calls them one
    /// after the other); nil if not found on the stack.
    let routine: Int?
    /// The object DRAW_ROOM_OBJECTS drew (CURRENT_OBJECT); nil for the others.
    let object: Int?

    init(_ mem: [UInt8], routine: Int?) {
        let address = mem[\.spritePointer]
        self.address = address
        rows = (0 ..< 16).map { mem[(address + $0) & 0xFFFF] }
        x = Int(mem[\.drawX])
        y = Int(mem[\.drawY])
        let patterns = (even: mem[\.patternEven], odd: mem[\.patternOdd])
        self.patterns = patterns
        colour = (0 ..< 0x20).first { mem[\.colourPattern0, $0] == patterns.even && mem[\.colourPattern1, $0] == patterns.odd }
        self.routine = routine
        object = routine == GameSymbols.address(\.drawRoomObjects) ? Int(mem[\.currentObject]) : nil
    }
}

/// Draws rooms the way the game does: the world's start-up code runs once
/// (all 6502 code), then for each room its draw phase (with CURRENT_ROOM set
/// to the room) on the 6502 emulator, with the native engine routines in
/// place: those the loader's `CodeCheck` found the code for.
/// `loop` runs the main loop from there (GameLoop).
nonisolated final class GameScreen {
    let phase: DrawPhase
    /// Native routines in use, with their entry points (shown in the viewer).
    let natives: [(native: Native, entry: UInt16)]
    /// The world at the first instruction of its main loop.
    private let started: Machine

    enum Failure: LocalizedError {
        case noMainLoop
        var errorDescription: String? { "The world's main loop was not found." }
    }

    init(world: World) throws {
        guard let phase = DrawPhase(in: world.mem, symbols: world.symbols) else { throw Failure.noMainLoop }
        self.phase = phase
        let machine = Machine(memory: world.mem, bank1: world.bank1, variant: world.codeCheck?.variant)
        machine.stirRandom()
        machine.apple.cpu.sp = 0xFF
        let start = UInt16(GameSymbols.address(\.worldStart))
        try machine.apple.cpu.call(start, stopAt: [UInt16(phase.loopStart)], maxSteps: 2_000_000)
        natives = machine.install(world.codeCheck?.natives ?? [])
        started = machine
    }

    /// Room `room` as the game draws it, with the canvas's layers as the
    /// loop keeps them (`GameLoop`): the natives' texts and wires on them,
    /// not on the page; the natives in `switchedOff` off, those of the
    /// layers in `discarding` drawing nowhere, as in the loop (`GameLoop`).
    func render(room: Int, switchedOff: Set<String> = [], discarding: Set<UInt8> = []) throws
        -> (screen: HiresScreen, machine: Machine) {
        let machine = started.copy()
        machine.layers = PageLayers()
        machine.apple.switchedOff = switchedOff
        machine.discardedLayers = discarding
        return (try phase.draw(room: room, on: machine), machine)
    }

    /// The engine's room routines, in the draw phase's order: tiles, texts, objects.
    private static let roomRoutines: [UInt16] = [\GameSymbols.drawRoomTiles, \.drawRoomTexts, \.drawRoomObjects]
        .map { UInt16(GameSymbols.address($0)) }

    /// Room `room` as the engine's room routines alone draw it
    /// (DRAW_ROOM_TILES, DRAW_ROOM_TEXTS, DRAW_ROOM_OBJECTS), as 6502 code on
    /// the world as its start-up code leaves it (which sets DRAW_VECTOR, the
    /// tiles' routine): no world code, no robots or wires.  For the rooms
    /// the draw phase doesn't draw: code rooms (their wall bytes, code, as
    /// tiles) and rooms where it fails.
    func drawRoomOnly(room: Int, switchedOff: Set<String> = []) throws -> HiresScreen {
        let machine = started.copy()
        machine.apple.switchedOff = switchedOff
        let cpu = machine.apple.cpu
        cpu.mem[\.currentRoom] = UInt8(room)
        for routine in GameScreen.roomRoutines {
            cpu.sp = 0xF0
            _ = try cpu.call(routine, maxSteps: 1_000_000)
        }
        return machine.drawnScreen()
    }

    /// The main loop, ready to run its first tick, drawing `room`; with a
    /// drive the loader runs when the world hands back to it (`Loader`).
    func loop(room: Int?, drive: DiskDrive? = nil) -> GameLoop {
        let machine = started.copy()
        if let drive { Loader.install(on: machine, drive: drive) }
        return GameLoop(machine: machine, phase: phase, room: room)
    }
}
