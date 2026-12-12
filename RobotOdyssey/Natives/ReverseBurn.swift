import Apple2Kit
import Foundation
import MOS6502

/// Reverse burning, the app's own in the Innovation Lab (v2.0;
/// Docs/Engine.md, *Reverse burning*): a burn with a chip that has a
/// program in the socket and an empty prototype – no gate, flip-flop or
/// node in its room and none of its 8 inner pins wired; other objects
/// there (chips, sensors, robots…) don't count – builds the chip's circuit
/// in the prototype instead of burning the chip empty.  The chip keeps its
/// program, a burn of the prototype makes it again.
///
/// It is a native at BURN_BUTTON (its switch BURN_BUTTON), run where the burner's code is the
/// Lab's (`InnovationLab20Symbols.burnerTick`): the original decides the
/// press, with the player, the prototype and the chip in their places.  The
/// circuit is then made by the lab's own code, as the player would make it:
/// each part by the toolbox (TOOLBOX_GATE, TOOLBOX_FLIP_FLOP, TOOLBOX_NODE)
/// and put in the prototype's room (SET_OBJECT_ROOM, FOLLOW_LINK), each wire
/// by the soldering pen (SOLDER_WIRE, twice), its tip put on the pin, with
/// TOUCH_ANY finding the pin's object (its sound and the wire being drawn
/// left out).  A source with several destinations goes through a chain of
/// nodes, as does a wire from an input pin to an output pin (the burn
/// sees only pins wired to a part).  A nested chip is one of the empty
/// chips, its program, length and pin directions written as a burn would.
/// The press tries it, memory put back after (`press`); it can be done, the
/// prototype flashes as a chip does in a burn: BURNER_CHIP is the
/// prototype (object 1, its pin 1) while it does, and BURN_FLASH, a native
/// too (`flash`, also where the tick gets there by a JMP), flashes the
/// prototype's body for it.  After the last flash the burner's tick puts
/// back the chip in the socket and the prototype's colours (`flashed`),
/// then builds the circuit (`make`): the prototype changes as the flashes
/// end.  Not enough parts left in the toolbox, empty chips, or a wire the
/// pen refuses: memory is put back as it was and CHIP TOO COMPLEX blinks
/// (BURN_ERROR), the chip unchanged.
///
/// The burner's tick also wipes a chip when the app asks
/// (`Machine.wipeChip`, the Chips pane's Wipe): the prototype its wires
/// cut and its gates, flip-flops and nodes put back in the toolbox, by the
/// lab's own code (`wipe`); a chip burnt empty by BURN_EMPTY_CHIP
/// (`wipe(chip:)`).  That and the end of the flashes are not switched off
/// with BURN_BUTTON.
///
/// The viewer shows the prototype as a chip: what a burn of it would make
/// now, by the burner's own compile on a copy (`burnPrototype`).
nonisolated struct ReverseBurn {
    /// The burn button's native, by the routine's name, and its switch
    /// (`Apple2Machine.switchedOff`): off, the burner burns as ever, no
    /// reverse burning.
    static let name = "BURN_BUTTON"
    /// BURN_FLASH in Swift (`flash`), its switch: off, the original code
    /// flashes (a reverse burn's flashes then pin 1, object 1).
    static let flashName = "BURN_FLASH"
    /// The worlds that have it: the Innovation Lab, by its burner's code,
    /// among those of the lab's engine in v2.0 (Chip Design has none).
    static let variant = Variant(engine: .lab, version: .v2_0)

    /// Where it runs, for the native's switch.
    static var entry: UInt16 { UInt16(IL.address(\.burnButton)) }
    static var flashEntry: UInt16 { UInt16(IL.address(\.burnFlash)) }

    /// The Innovation Lab's burner is in `mem`: reverse burning, the Chips pane's Wipe and its prototype work there.
    static func isInnovationLab(_ mem: [UInt8]) -> Bool {
        IL.map.burnerTick.code?.matches(mem) == true
    }

    /// Puts the natives in: BURN_BUTTON (reverse burning), BURN_FLASH, and
    /// on the burner's tick (not switched off) the end of the prototype's
    /// flashes and the wipe.
    static func install(on apple: Apple2Machine) -> [HookID] {
        [installBurn(on: apple), installFlash(on: apple), installTick(on: apple)]
    }

    private static func installFlash(on apple: Apple2Machine) -> HookID {
        let code = Fingerprint(\IL.burnFlash)
        // On the JMP too: the burner's tick gets there by one after the first flash.
        return apple.addNative(at: flashEntry, name: flashName, onJump: true) { call in
            guard code.matches(call.cpu.mem) else { return call.run() ?? 0 }
            return ReverseBurn(memoryOf: call.machine).flash()
        }
    }

    private static func installTick(on apple: Apple2Machine) -> HookID {
        let code = Fingerprint(\IL.burnerTick)
        return apple.addNative(at: UInt16(IL.address(\.burnerTick))) { call in
            let cpu = call.cpu
            guard code.matches(cpu.mem) else { return call.run() ?? 0 }
            if let m = call.machine.host as? Machine, let chip = m.wipeChip {
                m.wipeChip = nil
                let registers = cpu.registers, sp = cpu.sp, pc = cpu.pc
                let lab = ReverseBurn(call.machine)
                if chip == ChipSlot.prototypeID {
                    lab.wipe()
                } else if (0 ..< ChipSlot.count).contains(chip) {
                    lab.wipe(chip: ChipSlot.firstObject + chip)
                }
                cpu.registers = registers
                (cpu.sp, cpu.pc) = (sp, pc)
            }
            let lab = ReverseBurn(memoryOf: call.machine)
            let flashing = lab[\.burnFlashes] != 0 && Int(lab[\.burnerChip]) == prototype
            guard let cycles = call.run() else { return 0 }
            if flashing, lab[\.burnFlashes] == 0 {
                let registers = cpu.registers, sp = cpu.sp, pc = cpu.pc
                lab.flashed()
                var burn = ReverseBurn(call.machine)
                if burn.applies { burn.make() }
                cpu.registers = registers
                (cpu.sp, cpu.pc) = (sp, pc)
            }
            return cycles
        }
    }

    private static func installBurn(on apple: Apple2Machine) -> HookID {
        let code = Fingerprint(\IL.burnerTick)
        return apple.addNative(at: entry, name: name) { call in
            guard let cycles = call.run() else { return 0 }
            let cpu = call.cpu
            guard cpu.p & CPU6502.Flag.carry != 0, code.matches(cpu.mem) else { return cycles }
            let registers = cpu.registers, sp = cpu.sp, pc = cpu.pc
            var burn = ReverseBurn(call.machine)
            if burn.applies {
                burn.press()
                // No burn: BURN_BUTTON says the button wasn't pressed.
                cpu.registers = registers
                cpu.registers.carry = false
                (cpu.sp, cpu.pc) = (sp, pc)
            }
            return cycles
        }
    }

    // MARK: the plan

    /// What a wire's end is on.
    private enum End: Hashable {
        /// One of the prototype's inner pins, by its stored index.
        case pin(Int)
        /// Part p's output; its input k.
        case gateOutput(Int), gateInput(Int, Int)
        /// Part p's half h: its output (top) and its input (bottom).
        case flipFlopOutput(Int, Int), flipFlopInput(Int, Int)
        /// Part p's (a nested chip) pin, by its stored index.
        case chipPin(Int, Int)
        /// Node n's input (middle) and outputs (top and bottom).
        case nodeInput(Int), nodeTop(Int), nodeBottom(Int)

        /// The part or node it is on (`Item`); nil: a pin.
        var item: Item? {
            switch self {
            case .pin: nil
            case .gateOutput(let p), .gateInput(let p, _), .flipFlopOutput(let p, _), .flipFlopInput(let p, _),
                 .chipPin(let p, _): .part(p)
            case .nodeInput(let n), .nodeTop(let n), .nodeBottom(let n): .node(n)
            }
        }
    }

    /// A part of the program or a node: what is put in the prototype.
    private enum Item: Hashable {
        case part(Int), node(Int)
    }

    /// Why it can't be done.
    private enum Failure: Error {
        /// The program has what the prototype can't have.
        case unsupported
        /// Not enough of something left: gates, flip-flops, nodes, empty chips.
        case tooFew
        /// The lab's code didn't do what was asked.
        case refused
    }

    private typealias IL = InnovationLab20Symbols
    private static let lab = variant.symbols as! Lab20Symbols

    /// The pen's tip: object $FE, which follows the player (Engine.md).
    private static let tip = 0xFE
    /// The prototype, object 1 (its pin 1, which the rest follows), and its
    /// pins' colour, white, as the world starts.
    static let prototype = 1
    private static let white: UInt8 = 7
    /// The prototype's body: four pieces (sprite 0) following object 1, in
    /// the chips' colour (CHIPS_COLOUR's).
    static let body = 0x09 ... 0x0C
    static let chipColour: UInt8 = 6
    /// BURN_FLASH: the flashes a burn starts, the chip's and the button's
    /// colour while it burns (orange), the sounds of a flash and of the last.
    private static let flashes: UInt8 = 7, burning: UInt8 = 5
    private static let flashSound: UInt8 = 9, lastFlashSound: UInt8 = 0x0A
    /// The toolbox, object $E1, and the room the burner is in.
    private static let toolbox = 0xE1, burnerRoom = 6
    /// Where free parts are (TOOLBOX_RETURN).
    private static let partsRoom = 0x3F
    /// The parts by their objects: a gate (and its two input pins after
    /// it), a flip-flop's two halves, a node (`Lab20Symbols`, *The toolbox*).
    private static let gates = Array(stride(from: 0x67, through: 0xCD, by: 3))
    private static let flipFlops = Array(stride(from: 0x25, through: 0x37, by: 2))
    private static let nodes = Array(0xD1 ... 0xDF)
    /// GRAB_STATE on a new press of the button.
    private static let newPress: UInt8 = 1
    /// BURN_ERROR when a burn fails: CHIP TOO COMPLEX blinks.
    private static let failed: UInt8 = 0x0B
    /// A flip-flop's half on (orange) and off (white): its state, as a burn reads it.
    private static let on: UInt8 = 5, off: UInt8 = 7
    /// A chip pin's direction (CHIP_PINS).
    private static let unused: UInt8 = 0, input: UInt8 = 1, output: UInt8 = 2
    /// The language card's switches the burner throws: bank 1 read and
    /// written (chips 0-3), bank 2 (the engine's).
    private static let bank1: UInt16 = 0xC08B, bank2: UInt16 = 0xC083

    /// Where the parts go in the prototype's room: object x and y (y up)
    /// between the inner pins on the walls, below the top wall and above
    /// a gate's input pins over the bottom wall.
    private static let left = 0x12, right = 0x76, bottom = 0x1C, top = 0x98
    /// Rows of parts at most, and parts in a row before they overlap.
    private static let rows = 5, perRow = 8

    private let apple: Apple2Machine
    private var cpu: CPU6502 { apple.cpu }
    private var mem: [UInt8] { apple.cpu.mem }

    /// The chip in the socket and its program; nil: no program to build.
    private var chip = 0
    private var bytes: [UInt8] = []
    private var program: ChipProgram?

    /// For the routines that need no program: the machine's memory by name.
    private init(memoryOf apple: Apple2Machine) {
        self.apple = apple
    }

    private init(_ apple: Apple2Machine) {
        self.apple = apple
        chip = Int(self[\.burnerChip])
        guard (ChipSlot.firstObject ..< ChipSlot.firstObject + ChipSlot.count).contains(chip) else { return }
        bytes = chipBytes(chip)
        program = ChipParser.parse(bytes).program
    }

    // MARK: memory by name

    private subscript(_ s: KeyPath<Lab20Symbols, Byte>) -> UInt8 {
        get { cpu.mem[Self.lab[keyPath: s].address] }
        nonmutating set { cpu.mem[Self.lab[keyPath: s].address] = newValue }
    }

    private subscript(_ s: KeyPath<Lab20Symbols, Table>, _ i: Int) -> UInt8 {
        get { cpu.mem[Self.lab[keyPath: s].address + i] }
        nonmutating set { cpu.mem[Self.lab[keyPath: s].address + i] = newValue }
    }

    private subscript(_ s: KeyPath<IL, Byte>) -> UInt8 {
        get { cpu.mem[IL.address(s)] }
        nonmutating set { cpu.mem[IL.address(s)] = newValue }
    }

    private subscript(_ s: KeyPath<IL, Table>, _ i: Int) -> UInt8 {
        get { cpu.mem[IL.address(s) + i] }
        nonmutating set { cpu.mem[IL.address(s) + i] = newValue }
    }

    /// Chip object `object`'s 1K (chips 0-3 in bank 1).
    private func chipBytes(_ object: Int) -> [UInt8] {
        let page = chipPage(object)
        if page < 0xE000 {
            let ram = apple.languageCardRAM, at = page - 0xD000
            return Array(ram[at ..< at + ChipSlot.size])
        }
        return Array(mem[page ..< page + ChipSlot.size])
    }

    private func chipPage(_ object: Int) -> Int {
        Int(self[\.chipPages, object - ChipSlot.firstObject]) << 8
    }

    // MARK: when

    /// The chip has a program and the prototype is empty (`prototypeIsEmpty`).
    private var applies: Bool {
        guard let program, !program.isEmpty else { return false }
        return Self.prototypeIsEmpty(mem)
    }

    /// The inner pins, in stored order.
    private var prototypePins: [Int] { Self.prototypePins(mem) }

    // MARK: the prototype, in any memory

    private static func prototypePins(_ mem: [UInt8]) -> [Int] {
        (0 ..< 8).map { Int(mem[IL.address(\.prototypePins) + $0]) }
    }

    private static func value(_ mem: [UInt8], _ s: KeyPath<Lab20Symbols, Table>, _ i: Int) -> Int {
        Int(mem[lab[keyPath: s].address + i])
    }

    /// The prototype's room (its inner pins') and the objects in it.
    private static func prototypeRoom(_ mem: [UInt8]) -> (room: Int, objects: Set<Int>) {
        let room = value(mem, \.objRoom, prototypePins(mem)[0])
        var o = value(mem, \.roomFirstObject, room), objects: Set<Int> = []
        while o != World.noObject, objects.count < World.objectCount {
            objects.insert(o)
            o = value(mem, \.objNext, o)
        }
        return (room, objects)
    }

    /// The gates, flip-flops (their first halves) and nodes in the prototype's room.
    static func prototypeParts(_ mem: [UInt8]) -> [Int] {
        let objects = prototypeRoom(mem).objects
        return (gates + flipFlops + nodes).filter(objects.contains)
    }

    /// A wire on object `o`: its own (WIRE_TO, a node's source and bottom
    /// pin, a chip's pins) or one to it (WIRED_TO's tables).
    private static func isWired(_ mem: [UInt8], _ o: Int) -> Bool {
        if value(mem, \.wireTo, o) != 0 { return true }
        if nodes.contains(o), value(mem, \.nodeSource, o) != 0 || value(mem, \.nodeBottomTo, o) != 0 { return true }
        if (ChipSlot.firstObject ..< ChipSlot.firstObject + ChipSlot.count).contains(o) {
            let base = value(mem, \.chipPinBase, o)
            if (0 ..< 8).contains(where: { value(mem, \.chipPinObjects, base + $0) != 0 }) { return true }
        }
        return (1 ..< 0xFF).contains { value(mem, \.wireTo, $0) == o }
            || nodes.contains { value(mem, \.nodeBottomTo, $0) == o || value(mem, \.nodeSource, $0) == o }
            || (0 ..< 8 * ChipSlot.count).contains { value(mem, \.chipPinObjects, $0) == o }
    }

    /// The objects of a part: it and those that follow it (a gate's pins, a flip-flop's second half).
    private static func objects(ofPart p: Int) -> [Int] {
        gates.contains(p) ? [p, p + 1, p + 2] : flipFlops.contains(p) ? [p, p + 1] : [p]
    }

    /// The prototype is empty: no gate, flip-flop or node in its room, none
    /// of its inner pins wired.  Other objects there don't count.
    static func prototypeIsEmpty(_ mem: [UInt8]) -> Bool {
        prototypeParts(mem).isEmpty && !prototypePins(mem).contains { isWired(mem, $0) }
    }

    // MARK: doing it

    /// The press: the circuit tried and memory put back as it was; it can
    /// be built, the prototype flashes in place of the chip (built after
    /// the last flash, `make`, as a burn's chip changes as it starts);
    /// else the burner's error.
    private mutating func press() {
        let main = cpu.mem, card = apple.languageCardRAM
        let buildable = (try? build()) != nil
        apple.load(memory: main, languageCard: card)
        guard buildable else {
            self[\.burnError] = Self.failed
            return
        }
        self[\.burnerChip] = UInt8(Self.prototype)
        if apple.switchedOff.contains(Self.flashName) {
            _ = try? apple.call(Self.flashEntry)
        } else {
            _ = flash()
        }
    }

    /// After the flashes (the chip back in BURNER_CHIP): builds the
    /// circuit, or puts everything back and shows the burner's error (the
    /// lab changed while it flashed).
    private mutating func make() {
        let main = cpu.mem, card = apple.languageCardRAM
        do {
            try build()
        } catch {
            apple.load(memory: main, languageCard: card)
            self[\.burnError] = Self.failed
        }
    }

    private mutating func build() throws {
        guard let program else { throw Failure.unsupported }
        let parts = program.parts.filter { $0.kind != .node }
        let (wires, nodes) = try wiring(program, parts)
        // Enough of everything?
        let gates = parts.filter(\.kind.isGate).count, flipFlops = parts.filter { $0.kind == .flipFlop }.count
        let nested = parts.filter { $0.kind == .chip }
        let chips = emptyChips()
        guard gates <= Int(self[\.gatesLeft]), flipFlops <= Int(self[\.flipFlopsLeft]),
              nodes <= Int(self[\.nodesLeft]), nested.count <= chips.count
        else { throw Failure.tooFew }

        // The engine's variables the routines take, as they were.
        let kept: [KeyPath<Lab20Symbols, Byte>] = [\.currentObject, \.destinationRoom, \.moveDX, \.moveDY, \.touchResult]
        let values = kept.map { self[$0] }
        defer { for (s, v) in zip(kept, values) { self[s] = v } }

        let room = Int(self[\.objRoom, prototypePins[0]])
        let places = layout(parts: parts.count, nodes: nodes, wires: wires)
        var objects: [Item: Int] = [:]
        var spareChips = chips[...]
        for (p, part) in parts.enumerated() {
            let (x, y) = places[.part(p)]!
            switch part.kind {
            case .flipFlop:
                let half = try make(\.toolboxFlipFlop, left: \.flipFlopsLeft)
                objects[.part(p)] = half
                for (h, o) in ([half] + followers(of: half)).enumerated() where h < part.state.count {
                    self[\.objColour, o] = bytes[part.state[h]] != 0 ? Self.on : Self.off
                }
            case .chip:
                let object = spareChips.removeFirst()
                try burn(part.nested!, into: object, outside: program)
                objects[.part(p)] = object
            default:
                guard let kind = (0 ..< 8).first(where: { Int(self[\.toolboxGateKinds, $0]) == Self.opcode(part.kind) })
                else { throw Failure.unsupported }
                cpu.a = UInt8(kind)
                objects[.part(p)] = try make(\.toolboxGate, left: \.gatesLeft)
            }
            try place(objects[.part(p)]!, room: room, x: x, y: y)
        }
        for n in 0 ..< nodes {
            let (x, y) = places[.node(n)]!
            objects[.node(n)] = try make(\.toolboxNode, left: \.nodesLeft)
            try place(objects[.node(n)]!, room: room, x: x, y: y)
        }

        // The pen in hand, nothing started; its tip as it was after.
        let tipPlace = (self[\.objX, Self.tip], self[\.objY, Self.tip], self[\.objColour, Self.tip])
        defer { (self[\.objX, Self.tip], self[\.objY, Self.tip], self[\.objColour, Self.tip]) = tipPlace }
        self[\.solderPin] = 0
        self[\.solderOutputs] = 0
        self[\.solderNode] = 0
        self[\.solderInputs] = 0
        self[\.unsoldering] = 0
        for (a, b) in wires {
            try solder(a, b, objects)
        }
        self[\.grabState] = 0xFF
    }

    /// The opcode of a gate's kind (TOOLBOX_GATE_KINDS).
    private static func opcode(_ kind: ChipProgram.Kind) -> Int {
        switch kind {
        case .and: 1
        case .or: 2
        case .xor: 3
        default: 4
        }
    }

    // MARK: the flashes

    /// BURN_FLASH ($908D) in Swift: the first call (BURN_FLASHES 0) starts
    /// 7 flashes, the chip and the burn button (BURN_BUTTON_COLOUR) orange;
    /// each call after shows the next colour (BURN_COLOURS) with its sound
    /// (WORLD_SOUND in the burner's room, the original's), the last its own
    /// and the button white again.  The chip is BURNER_CHIP's object, but
    /// the prototype's body (`body`) when that is the prototype: a reverse
    /// burn's flashes (the original would flash its pin 1).  Registers as
    /// the original leaves them; the cycles the sound's code takes.
    private func flash() -> UInt64 {
        let burner = self[\.burnerChip]
        let objects = Int(burner) == Self.prototype ? Array(Self.body) : [Int(burner)]
        let left = self[\.burnFlashes]
        guard left != 0 else {
            self[\.burnFlashes] = Self.flashes
            self[\.burnButtonColour] = Self.burning
            for o in objects { self[\.objColour, o] = Self.burning }
            cpu.a = Self.burning
            cpu.y = burner
            cpu.p &= ~(CPU6502.Flag.zero | CPU6502.Flag.negative)
            return 0
        }
        let colour = self[\.burnColours, Int(left) - 1]
        self[\.burnFlashes] = left - 1
        for o in objects { self[\.objColour, o] = colour }
        if left == 1 { self[\.burnButtonColour] = Self.white }
        cpu.y = burner
        cpu.x = left == 1 ? Self.lastFlashSound : Self.flashSound
        cpu.a = UInt8(Self.burnerRoom)
        let start = cpu.cycles
        _ = try? apple.call(UInt16(Self.lab.worldSound.address))
        return cpu.cycles &- start
    }

    /// The prototype's flashes over: its pin 1 white and its body the
    /// chips' colour again, BURNER_CHIP the chip in the socket
    /// (CHIP_IN_SOCKET, in the burner's room), 0 none.
    private func flashed() {
        self[\.objColour, Self.prototype] = Self.white
        for o in Self.body { self[\.objColour, o] = Self.chipColour }
        self[\.burnerChip] = 0
        for chip in ChipSlot.firstObject ..< ChipSlot.firstObject + ChipSlot.count
        where Int(self[\.objRoom, chip]) == Self.burnerRoom {
            cpu.y = UInt8(chip)
            guard (try? apple.call(UInt16(IL.address(\.chipInSocket)))) != nil else { break }
            if cpu.p & CPU6502.Flag.carry != 0 {
                self[\.burnerChip] = UInt8(chip)
                break
            }
        }
    }

    // MARK: the wipe

    /// Wipes the prototype, as the player would: each inner pin and part
    /// carried out of the room, which cuts its wires (CARRY_WIRES, its
    /// CARRY_ROOM another room), then each part put back in the toolbox
    /// (TOOLBOX_RETURN, held over it), the objects that follow them after
    /// them (MOVE_LINKED_OBJECTS); no sound.  Other objects in the room
    /// stay.  A part held, or a wire started at one, is let go.  Anything
    /// refused: memory as it was.
    private func wipe() {
        guard !Self.prototypeIsEmpty(mem) else { return }
        let main = cpu.mem, card = apple.languageCardRAM
        let lab = Self.lab
        let quiet = apple.addHook(at: UInt16(lab.worldSound.address)) { apple in
            apple.cpu.returnFromSubroutine()
            return true
        }
        defer { apple.removeHook(quiet) }
        let kept: [KeyPath<Lab20Symbols, Byte>] = [\.heldObject, \.grabState, \.carryRoom, \.currentObject,
                                                   \.destinationRoom, \.pointX, \.pointY, \.maskTemp, \.tipChipPin]
        let values = kept.map { self[$0] }
        let room = Int(self[\.objRoom, prototypePins[0]])
        let parts = Self.prototypeParts(mem)
        do {
            // The wires.
            let elsewhere = UInt8(room == Self.partsRoom ? Self.partsRoom - 1 : Self.partsRoom)
            for o in prototypePins + parts {
                self[\.heldObject] = UInt8(o)
                self[\.carryRoom] = elsewhere
                try apple.call(UInt16(lab.carryWires.address))
            }
            let objects = parts.flatMap(Self.objects(ofPart:))
            guard !(prototypePins + objects).contains(where: { Self.isWired(mem, $0) }) else { throw Failure.refused }
            // The parts.
            let left: [KeyPath<Lab20Symbols, Byte>] = [\.gatesLeft, \.flipFlopsLeft, \.nodesLeft]
            let (x, y) = (self[\.objX, Self.toolbox], self[\.objY, Self.toolbox])
            for p in parts {
                let before = left.map { Int(self[$0]) }.reduce(0, +)
                self[\.heldObject] = UInt8(p)
                self[\.objX, p] = x &+ 0x20
                self[\.objY, p] = y &+ 0x10
                try apple.call(UInt16(lab.toolboxReturn.address))
                guard left.map({ Int(self[$0]) }).reduce(0, +) == before + 1,
                      Int(self[\.objRoom, p]) == Self.partsRoom
                else { throw Failure.refused }
            }
            try apple.call(UInt16(lab.moveLinkedObjects.address))
            for (s, v) in zip(kept, values) { self[s] = v }
            // Let go of what is gone.
            if objects.contains(Int(self[\.heldObject])) {
                self[\.heldObject] = UInt8(World.noObject)
                self[\.carryRoom] = 0
            }
            if objects.contains(Int(self[\.solderPin])) {
                self[\.solderPin] = 0
                self[\.solderOutputs] = 0
                self[\.solderNode] = 0
                self[\.solderInputs] = 0
            }
        } catch {
            apple.load(memory: main, languageCard: card)
        }
    }

    /// Burns chip `object` empty, by BURN_EMPTY_CHIP: EMPTY_CHIP's bytes
    /// in its page (bank 1 for chips 0-3), its length 11, its pins unused.
    /// BURNER_CHIP and BURN_PAGE as they were after.  Its wires stay.
    private func wipe(chip object: Int) {
        let kept = (self[\.burnerChip], self[\IL.burnPage])
        defer { (self[\.burnerChip], self[\IL.burnPage]) = kept }
        let page = chipPage(object), bank = apple.languageCardBank
        self[\.burnerChip] = UInt8(object)
        self[\IL.burnPage] = UInt8(page >> 8)
        if page < 0xE000 { apple.throwSwitch(Self.bank1) }
        _ = try? apple.call(UInt16(IL.address(\.burnEmptyChip)))
        if page < 0xE000, bank == 2 { apple.throwSwitch(Self.bank2) }
    }

    // MARK: the wires

    /// The wires, each from its source to its destination, and the nodes
    /// they take.  Every output list of a part, and every node list (a pin
    /// of the chip or of a nested chip to others) is a source with its
    /// destinations: one goes straight to it, more through a chain of nodes
    /// (each node's top to one, its bottom to the next node, the last's to
    /// the last), as does a pin to a pin.
    private func wiring(_ program: ChipProgram, _ parts: [ChipProgram.Part]) throws -> ([(End, End)], Int) {
        var destination: [Int: End] = [:], source: [Int: End] = [:]
        for (i, b) in program.pinBytes.enumerated() {
            destination[b] = .pin(i)
            source[b] = .pin(i)
        }
        for (p, part) in parts.enumerated() {
            switch part.kind {
            case .flipFlop:
                for (k, b) in part.inputs.enumerated() { destination[b] = .flipFlopInput(p, k) }
            case .chip:
                for (i, b) in part.nested!.pinBytes.enumerated() {
                    destination[b] = .chipPin(p, i)
                    source[b] = .chipPin(p, i)
                }
            default:
                for (k, b) in part.inputs.enumerated() { destination[b] = .gateInput(p, k) }
            }
        }
        // Each source's destinations, in the program's order.
        var lists: [(End, [Int])] = []
        func add(_ from: End, _ to: [Int]) {
            if let i = lists.firstIndex(where: { $0.0 == from }) { lists[i].1 += to } else { lists.append((from, to)) }
        }
        var p = 0
        for part in program.parts {
            switch part.kind {
            case .node:
                guard let from = part.inputs.first.flatMap({ source[$0] }) else { throw Failure.unsupported }
                add(from, part.outputs[0])
                continue
            case .flipFlop:
                for h in 0 ..< 2 { add(.flipFlopOutput(p, h), part.outputs[h]) }
            case .chip:
                break
            default:
                add(.gateOutput(p), part.outputs[0])
            }
            p += 1
        }
        var wires: [(End, End)] = [], nodes = 0, taken: Set<End> = []
        for (from, bytes) in lists {
            var to: [End] = []
            for b in bytes {
                guard let end = destination[b] else { throw Failure.unsupported }
                if !to.contains(end) { to.append(end) }
            }
            guard !to.isEmpty else { continue }
            // An input takes one wire.
            guard taken.isDisjoint(with: to) else { throw Failure.unsupported }
            taken.formUnion(to)
            if to.count == 1, !(from.item == nil && to[0].item == nil) {
                wires.append((from, to[0]))
                continue
            }
            var feed = from
            for (i, end) in to.enumerated() {
                if i == to.count - 1 && to.count > 1 {
                    wires.append((.nodeBottom(nodes - 1), end))
                    break
                }
                wires.append((feed, .nodeInput(nodes)))
                wires.append((.nodeTop(nodes), end))
                feed = .nodeBottom(nodes)
                nodes += 1
            }
        }
        return (wires, nodes)
    }

    /// One wire: the pen pressed on `a`, then on `b`; it must have started
    /// at the first and been made at the second.
    private func solder(_ a: End, _ b: End, _ objects: [Item: Int]) throws {
        let tables = Self.lab.wireTo.address ..< Self.lab.chipPinObjects.address + 8 * ChipSlot.count
        let before = Array(mem[tables])
        try press(a, objects)
        guard self[\.solderPin] != 0 else { throw Failure.refused }
        try press(b, objects)
        guard self[\.solderPin] == 0, Array(mem[tables]) != before else { throw Failure.refused }
    }

    /// The pen's tip put on `end` and the button pressed: SOLDER_WIRE, with
    /// TOUCH_ANY finding the end's object, no sound and no wire drawn.
    private func press(_ end: End, _ objects: [Item: Int]) throws {
        let (object, dx, dy) = touch(end, objects)
        self[\.objX, Self.tip] = self[\.objX, object] &+ UInt8(bitPattern: Int8(dx))
        self[\.objY, Self.tip] = self[\.objY, object] &+ UInt8(bitPattern: Int8(dy))
        self[\.grabState] = Self.newPress
        let lab = Self.lab
        let found = apple.addHook(at: UInt16(lab.touchAny.address)) { apple in
            let cpu = apple.cpu
            cpu.mem[lab.currentObject.address] = UInt8(object)
            cpu.mem[lab.touchResult.address] = 1
            cpu.a = 1
            cpu.registers.nz(1)
            cpu.returnFromSubroutine()
            return true
        }
        let quiet = [lab.worldSound, lab.drawSolderWire].map { routine in
            apple.addHook(at: UInt16(routine.address)) { apple in
                apple.cpu.returnFromSubroutine()
                return true
            }
        }
        defer { ([found] + quiet).forEach(apple.removeHook) }
        try apple.call(UInt16(lab.solderWire.address))
    }

    /// The object TOUCH_ANY finds for `end`, and where the tip goes from it:
    /// TIP_ON_PIN picks a gate's, a node's, a flip-flop's or a chip's pin
    /// by where the tip is.
    private func touch(_ end: End, _ objects: [Item: Int]) -> (object: Int, dx: Int, dy: Int) {
        switch end {
        case .pin(let i):
            return (prototypePins[i], 0, 0)
        case .gateOutput(let p):
            return (objects[.part(p)]!, 3, 14)           // the top, past y + 6
        case .gateInput(let p, let k):
            return (followers(of: objects[.part(p)]!)[k], 0, 0)
        case .flipFlopOutput(let p, let h), .flipFlopInput(let p, let h):
            let half = ([objects[.part(p)]!] + followers(of: objects[.part(p)]!))[h]
            if case .flipFlopOutput = end { return (half, 0, 12) }      // above y + 4
            return (half, 0, 1)
        case .chipPin(let p, let i):
            // Left (x + 1 and less) or right, then 4 bands down from y + 7.
            return (objects[.part(p)]!, i < 4 ? 0 : 5, [10, 5, 1, -2][i % 4])
        case .nodeInput(let n):
            return (objects[.node(n)]!, 3, 3)            // y to y + 6
        case .nodeTop(let n):
            return (objects[.node(n)]!, 3, 10)           // past y + 6
        case .nodeBottom(let n):
            return (objects[.node(n)]!, 3, -1)           // below y
        }
    }

    // MARK: the parts

    /// Runs a toolbox routine: the part it made (CURRENT_OBJECT); it must
    /// have taken one off `left`.
    private func make(_ routine: KeyPath<Lab20Symbols, Routine>, left: KeyPath<Lab20Symbols, Byte>) throws -> Int {
        let before = self[left]
        try apple.call(UInt16(Self.lab[keyPath: routine].address))
        guard self[left] == before &- 1 else { throw Failure.tooFew }
        return Int(self[\.currentObject])
    }

    /// Puts `object` at (x, y) in `room`, and the objects that follow it
    /// (a gate's pins, a flip-flop's second half) where they follow it.
    private func place(_ object: Int, room: Int, x: Int, y: Int) throws {
        self[\.currentObject] = UInt8(object)
        self[\.destinationRoom] = UInt8(room)
        try apple.call(UInt16(Self.lab.setObjectRoom.address))
        self[\.objX, object] = UInt8(x)
        self[\.objY, object] = UInt8(y)
        for f in followers(of: object) {
            self[\.moveDX] = self[\.objLinkDX, f]
            self[\.moveDY] = self[\.objLinkDY, f]
            (cpu.x, cpu.y) = (UInt8(f), UInt8(object))
            try apple.call(UInt16(Self.lab.followLink.address))
        }
    }

    /// The objects that follow `object` (OBJ_LINK), by number.
    private func followers(of object: Int) -> [Int] {
        (0 ..< World.objectCount - 1).filter { $0 != object && Int(self[\.objLink, $0]) == object }
    }

    /// The chips that can be a nested chip: empty, no wire on a pin, not
    /// the one in the socket, not held.
    private func emptyChips() -> [Int] {
        (ChipSlot.firstObject ..< ChipSlot.firstObject + ChipSlot.count).filter { object in
            let base = Int(self[\.chipPinBase, object])
            return object != chip && object != Int(self[\.heldObject])
                && ChipParser.parse(chipBytes(object)).program?.isEmpty == true
                && (0 ..< 8).allSatisfy { self[\.chipPinObjects, base + $0] == 0 }
        }
    }

    /// Writes `nested`'s program into chip `object` as a burn would: its
    /// bytes, its length, its pins' directions – an output where its parts
    /// write a pin or the chip around reads one, an input where its nodes
    /// read one or the chip around writes it.
    private func burn(_ nested: ChipProgram, into object: Int, outside: ChipProgram) throws {
        var directions = [UInt8](repeating: Self.unused, count: 8)
        func mark(_ byte: Int, _ direction: UInt8) throws {
            guard let i = nested.pinBytes.firstIndex(of: byte) else { return }
            guard directions[i] == Self.unused || directions[i] == direction else { throw Failure.unsupported }
            directions[i] = direction
        }
        for part in nested.parts {
            if part.kind == .node { try part.inputs.forEach { try mark($0, Self.input) } }
            for list in part.outputs { try list.forEach { try mark($0, Self.output) } }
        }
        for part in outside.parts where part.nested != nested {
            if part.kind == .node { try part.inputs.forEach { try mark($0, Self.output) } }
            for list in part.outputs { try list.forEach { try mark($0, Self.input) } }
        }
        let page = chipPage(object), code = bytes[nested.start ..< nested.start + nested.length]
        let bank1 = page < 0xE000, bank = apple.languageCardBank
        if bank1 { apple.throwSwitch(Self.bank1) }
        cpu.mem.replaceSubrange(page ..< page + code.count, with: code)
        if bank1, bank == 2 { apple.throwSwitch(Self.bank2) }
        self[\.chipLengthsLow, object] = UInt8(nested.length & 0xFF)
        self[\.chipLengthsHigh, object] = UInt8(nested.length >> 8)
        let base = Int(self[\.chipPinBase, object])
        for (i, d) in directions.enumerated() { self[\.chipPins, base + i] = d }
    }

    // MARK: where they go

    /// Each part's and node's place: in rows from the bottom up by how far
    /// it is from the chip's inputs (the longest way there, a loop's wire
    /// left out), so wires go up into the parts' inputs below them; a row's
    /// parts by where those feeding them are.  Five rows, eight in a row
    /// before they overlap.
    private func layout(parts: Int, nodes: Int, wires: [(End, End)]) -> [Item: (Int, Int)] {
        let items = (0 ..< parts).map(Item.part) + (0 ..< nodes).map(Item.node)
        var feeders: [Item: [Item]] = [:]
        for (a, b) in wires {
            if let to = b.item, let from = a.item, from != to { feeders[to, default: []].append(from) }
        }
        var level: [Item: Int] = [:], visiting: Set<Item> = []
        func depth(_ item: Item) -> Int {
            if let l = level[item] { return l }
            visiting.insert(item)
            let l = (feeders[item] ?? []).filter { !visiting.contains($0) }.map { depth($0) + 1 }.max() ?? 0
            visiting.remove(item)
            level[item] = l
            return l
        }
        let ordered = items.map { ($0, depth($0)) }.sorted { $0.1 < $1.1 }
        let levels = Set(ordered.map(\.1)).count
        let rowCount = min(Self.rows, max(levels, (items.count + Self.perRow - 1) / Self.perRow))
        let capacity = max(1, (items.count + rowCount - 1) / rowCount)
        // Rows filled in order, a new one at a new level while there are rows for the levels left.
        var rows: [[Item]] = [[]]
        var levelsLeft = levels
        for (i, (item, l)) in ordered.enumerated() {
            if i > 0, l != ordered[i - 1].1 {
                levelsLeft -= 1
                if !rows[rows.count - 1].isEmpty, rows.count + levelsLeft <= rowCount { rows.append([]) }
            }
            if rows[rows.count - 1].count >= capacity, rows.count < rowCount { rows.append([]) }
            rows[rows.count - 1].append(item)
        }
        var places: [Item: (Int, Int)] = [:]
        for (r, row) in rows.enumerated() {
            let y = rows.count == 1 ? (Self.bottom + Self.top) / 2
                : Self.bottom + r * (Self.top - Self.bottom) / (rows.count - 1)
            // By the places of those feeding them, which rows below have;
            // those fed by none of them first, in order.
            func key(_ i: Int, _ item: Item) -> (Int, Double) {
                let xs = (feeders[item] ?? []).compactMap { places[$0]?.0 }
                return xs.isEmpty ? (0, Double(i)) : (1, Double(xs.reduce(0, +)) / Double(xs.count))
            }
            let sorted = row.enumerated().sorted { key($0.0, $0.1) < key($1.0, $1.1) }.map(\.1)
            let width = Self.right - Self.left
            for (i, item) in sorted.enumerated() {
                places[item] = (Self.left + (2 * i + 1) * width / (2 * sorted.count) - 3, y)
            }
        }
        return places
    }
}

// MARK: the prototype as a chip

nonisolated extension ReverseBurn {
    /// A burn of the prototype as it is now (`ChipSlot.prototype`): its
    /// program, its pins' directions; `tooComplex` when the burn would fail
    /// (BURN_ERROR: CHIP TOO COMPLEX).
    struct Burnt {
        let bytes: [UInt8]
        let directions: [UInt8]
        let tooComplex: Bool
    }

    /// Where the copy's burn writes: hi-res page 2, which a burn doesn't read.
    private static let scratchPage: UInt8 = 0x40

    /// What a burn of the prototype would make now: the burner's own
    /// compile (BURN_COMPILE, as after a press) on a copy of `memory` and
    /// `bank1`, the chip it burns into one the prototype can't have in it
    /// (in another room, else not wired), its page made the scratch page.
    /// As a burn does: the parts walked back from the output pins (others
    /// left out), the values those of the pins', gates' and flip-flops'
    /// colours, nested chips' programs copied as they are.  Nil: not the
    /// Innovation Lab, no chip to burn into, or the code failed.
    static func burnPrototype(memory: [UInt8], bank1: [UInt8]) -> Burnt? {
        guard isInnovationLab(memory) else { return nil }
        let machine = Machine(memory: memory, bank1: bank1, variant: nil)
        // A new machine reads ROM at $D000-$FFFF (none here): the card's RAM
        // read and written, bank 2, as the running game has it.  Without it
        // the compile's calls into the engine there ($F343 for a part in
        // the prototype) hit zeros.
        machine.apple.throwSwitch(Self.bank2)
        let lab = ReverseBurn(memoryOf: machine.apple)
        let room = prototypeRoom(memory).room
        let chips = Array(ChipSlot.firstObject ..< ChipSlot.firstObject + ChipSlot.count)
        func unwired(_ o: Int) -> Bool {
            let base = value(memory, \.chipPinBase, o)
            return (0 ..< 8).allSatisfy { value(memory, \.chipPinObjects, base + $0) == 0 }
        }
        guard let chip = chips.first(where: { value(memory, \.objRoom, $0) != room }) ?? chips.first(where: unwired)
        else { return nil }
        lab[\.burnerChip] = UInt8(chip)
        lab[\.chipPages, chip - ChipSlot.firstObject] = scratchPage
        lab[\IL.burnError] = 0
        do {
            _ = try machine.apple.call(UInt16(IL.address(\.burnCompile)), maxSteps: 2_000_000)
        } catch {
            return nil
        }
        if lab[\IL.burnError] != 0 { return Burnt(bytes: [], directions: [], tooComplex: true) }
        let at = Int(scratchPage) << 8, base = Int(lab[\.chipPinBase, chip])
        return Burnt(bytes: Array(machine.apple.cpu.mem[at ..< at + ChipSlot.size]),
                     directions: (0 ..< 8).map { lab[\.chipPins, base + $0] }, tooComplex: false)
    }
}
