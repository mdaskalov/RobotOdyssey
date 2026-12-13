import Apple2Kit
import CoreGraphics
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
        /// Node n's input (middle) and its outputs 0 and 1 (top and bottom,
        /// or the other way round: `Plan.swapped`).
        case nodeInput(Int), nodeOutput(Int, Int)

        /// The part or node it is on (`Item`); nil: a pin.
        var item: Item? {
            switch self {
            case .pin: nil
            case .gateOutput(let p), .gateInput(let p, _), .flipFlopOutput(let p, _), .flipFlopInput(let p, _),
                 .chipPin(let p, _): .part(p)
            case .nodeInput(let n), .nodeOutput(let n, _): .node(n)
            }
        }
    }

    /// A part of the program or a node: what is put in the prototype.
    private enum Item: Hashable {
        case part(Int), node(Int)
    }

    /// A source and the ends its value goes to.
    private typealias Net = (from: End, to: [End])

    /// The circuit as it is built: the wires in the order they are made,
    /// the nodes, where each part and node goes (object x and y) and how
    /// it lies.
    private struct Plan {
        var wires: [(End, End)] = []
        var nodes = 0
        var places: [Item: (x: Int, y: Int)] = [:]
        /// Gates upside down: output at the bottom, inputs on top (odd TOOLBOX_GATE kinds).
        var down: Set<Int> = []
        /// Gates whose inputs are the other way round (input k on pin 1 - k).
        var swapped: Set<Int> = []
        /// Nodes whose output 0 is the bottom one.
        var flipped: Set<Int> = []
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

    /// Where the parts go in the prototype's room, in screen units (x two
    /// pixels an object x, y one line, up): between the inner pins on the
    /// walls, the top wall and the bottom wall; the grids tried there, the
    /// first with room enough (cells for a fifth more parts) – the last
    /// overlaps.
    private static let area = CGRect(x: 0x11 * 2, y: 0x12, width: (0x7B - 0x11) * 2, height: 0xAA - 0x12)
    private static let grids = [(8, 5), (9, 6), (10, 7), (11, 8), (12, 9)]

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
        let nets = try wiring(program, parts)
        let nodes = nets.reduce(0) { n, net in n + (net.to.count > 1 ? net.to.count - 1 : net.from.item == nil && net.to[0].item == nil ? 1 : 0) }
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
        let plan = plan(parts, nets)
        var objects: [Item: Int] = [:]
        var spareChips = chips[...]
        for (p, part) in parts.enumerated() {
            let (x, y) = plan.places[.part(p)]!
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
                // Even kinds up, odd ones upside down.
                let down = plan.down.contains(p) ? 1 : 0
                guard let kind = (0 ..< 8).first(where: { Int(self[\.toolboxGateKinds, $0]) == Self.opcode(part.kind) && $0 % 2 == down })
                else { throw Failure.unsupported }
                cpu.a = UInt8(kind)
                objects[.part(p)] = try make(\.toolboxGate, left: \.gatesLeft)
            }
            try place(objects[.part(p)]!, room: room, x: x, y: y)
        }
        for n in 0 ..< plan.nodes {
            let (x, y) = plan.places[.node(n)]!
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
        for (a, b) in plan.wires {
            try solder(a, b, objects, plan)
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

    /// Each source with its destinations: every output list of a part, and
    /// every node list (a pin of the chip or of a nested chip to others),
    /// in the program's order.  An input takes one wire.  How they are
    /// wired, through nodes where there are several, is the plan's (`plan`).
    private func wiring(_ program: ChipProgram, _ parts: [ChipProgram.Part]) throws -> [Net] {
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
        var nets: [Net] = [], taken: Set<End> = []
        for (from, bytes) in lists {
            var to: [End] = []
            for b in bytes {
                guard let end = destination[b] else { throw Failure.unsupported }
                if !to.contains(end) { to.append(end) }
            }
            guard !to.isEmpty else { continue }
            guard taken.isDisjoint(with: to) else { throw Failure.unsupported }
            taken.formUnion(to)
            nets.append((from, to))
        }
        return nets
    }

    /// One wire: the pen pressed on `a`, then on `b`; it must have started
    /// at the first and been made at the second.
    private func solder(_ a: End, _ b: End, _ objects: [Item: Int], _ plan: Plan) throws {
        let tables = Self.lab.wireTo.address ..< Self.lab.chipPinObjects.address + 8 * ChipSlot.count
        let before = Array(mem[tables])
        try press(a, objects, plan)
        guard self[\.solderPin] != 0 else { throw Failure.refused }
        try press(b, objects, plan)
        guard self[\.solderPin] == 0, Array(mem[tables]) != before else { throw Failure.refused }
    }

    /// The pen's tip put on `end` and the button pressed: SOLDER_WIRE, with
    /// TOUCH_ANY finding the end's object, no sound and no wire drawn.
    private func press(_ end: End, _ objects: [Item: Int], _ plan: Plan) throws {
        let (object, dx, dy) = touch(end, objects, plan)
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
    private func touch(_ end: End, _ objects: [Item: Int], _ plan: Plan) -> (object: Int, dx: Int, dy: Int) {
        switch end {
        case .pin(let i):
            return (prototypePins[i], 0, 0)
        case .gateOutput(let p):
            // Up: the top, past y + 6; upside down: the bottom, y and below.
            return (objects[.part(p)]!, 3, plan.down.contains(p) ? 0 : 14)
        case .gateInput(let p, let k):
            return (followers(of: objects[.part(p)]!)[plan.swapped.contains(p) ? 1 - k : k], 0, 0)
        case .flipFlopOutput(let p, let h), .flipFlopInput(let p, let h):
            let half = ([objects[.part(p)]!] + followers(of: objects[.part(p)]!))[h]
            if case .flipFlopOutput = end { return (half, 0, 12) }      // above y + 4
            return (half, 0, 1)
        case .chipPin(let p, let i):
            // Left (x + 1 and less) or right, then 4 bands down from y + 7.
            return (objects[.part(p)]!, i < 4 ? 0 : 5, [10, 5, 1, -2][i % 4])
        case .nodeInput(let n):
            return (objects[.node(n)]!, 3, 3)            // y to y + 6
        case .nodeOutput(let n, let k):
            // The top past y + 6, the bottom below y.
            return (objects[.node(n)]!, 3, (k == 1) != plan.flipped.contains(n) ? -1 : 10)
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

    /// Where the parts and nodes go and how they lie (`CircuitPlacer`, as
    /// the chip view lays out a chip): the parts first, each source's wires
    /// straight to its destinations; then each source with several gets a
    /// tree of nodes, its destinations by height (the higher first), each
    /// node's output 0 to the upper half, 1 to the lower (a pin to a pin:
    /// a node of its own), and all are placed again, the parts from where
    /// they were.  A gate lies up or upside down, its inputs either way
    /// round (a NOT's one), a node either way up; flip-flops (outputs up)
    /// and chips as they are.
    private func plan(_ parts: [ChipProgram.Part], _ nets: [Net]) -> Plan {
        let anchors = prototypePins.enumerated().map { i, o in
            // The pin's wire end (left wall: its right side, right wall: its left), into the room.
            let left = i < 4, x = Int(self[\.objX, o]) + (left ? 5 : 1), y = Int(self[\.objY, o]) + 7
            return CircuitPlacer.Anchor(point: CGPoint(x: 2 * x, y: y), facing: CGVector(dx: left ? 1 : -1, dy: 0))
        }
        let partItems = parts.map { Self.shapes(of: $0.kind) }
        func placerEnd(_ e: End) -> CircuitPlacer.End {
            switch e {
            case .pin(let i): .anchor(i)
            case .gateOutput(let p): .item(p, 0)
            case .gateInput(let p, let k): .item(p, 1 + k)
            case .flipFlopOutput(let p, let h): .item(p, h)
            case .flipFlopInput(let p, let h): .item(p, 2 + h)
            case .chipPin(let p, let i): .item(p, i)
            case .nodeInput(let n): .item(parts.count + n, 0)
            case .nodeOutput(let n, let k): .item(parts.count + n, 1 + k)
            }
        }
        func placer(_ items: [CircuitPlacer.Item], _ wires: [(End, End, Int)]) -> CircuitPlacer {
            let units = items.count + items.count / 5
            let (columns, rows) = Self.grids.first { $0.0 * $0.1 >= units } ?? Self.grids.last!
            let grid = CircuitPlacer.Grid(origin: Self.area.origin,
                                          cell: CGSize(width: Self.area.width / CGFloat(columns), height: Self.area.height / CGFloat(rows)),
                                          columns: columns, rows: rows)
            return CircuitPlacer(items: items, anchors: anchors,
                                 wires: wires.map { CircuitPlacer.Wire(a: placerEnd($0.0), b: placerEnd($0.1), net: $0.2) },
                                 grid: grid, costs: Self.costs)
        }

        // The parts alone.
        var direct: [(End, End, Int)] = []
        for (k, net) in nets.enumerated() {
            for to in net.to where net.from.item != nil || to.item != nil { direct.append((net.from, to, k)) }
        }
        let first = placer(partItems, direct)
        let placed = first.place()
        func height(_ e: End) -> CGFloat {
            let end = placerEnd(e)
            switch end.owner {
            case .anchor(let a): return anchors[a].point.y
            case .item(let i):
                return placed.centres[i].y + partItems[i].shapes[placed.shapes[i]].ports[end.port].offset.dy
            }
        }

        // The node trees.
        var plan = Plan(), wires: [(End, End, Int)] = []
        func tree(_ feed: End, _ ends: ArraySlice<End>, _ net: Int) {
            if ends.count == 1, feed.item != nil || ends.first!.item != nil {
                wires.append((feed, ends.first!, net))
                return
            }
            let n = plan.nodes
            plan.nodes += 1
            wires.append((feed, .nodeInput(n), net))
            let half = ends.startIndex + (ends.count + 1) / 2
            tree(.nodeOutput(n, 0), ends[..<half], net)
            if half < ends.endIndex { tree(.nodeOutput(n, 1), ends[half...], net) }
        }
        for (k, net) in nets.enumerated() {
            let sorted = net.to.enumerated().sorted { (-height($0.1), $0.0) < (-height($1.1), $1.0) }.map(\.1)
            tree(net.from, sorted[...], k)
        }

        // All again.
        let node = CircuitPlacer.Item(shapes: Self.nodeShapes)
        let second = placer(partItems + Array(repeating: node, count: plan.nodes), wires)
        let start = placed.centres.map { Optional($0) } + Array(repeating: nil, count: plan.nodes)
        let final = second.place(start: start, startShapes: placed.shapes + Array(repeating: 0, count: plan.nodes))
        plan.wires = wires.map { ($0.0, $0.1) }
        for (i, c) in final.centres.enumerated() {
            let shape = final.shapes[i]
            if i < parts.count {
                let kind = parts[i].kind
                switch kind {
                case .flipFlop: plan.places[.part(i)] = Self.object(c, dx: 12, dy: 8)
                case .chip: plan.places[.part(i)] = Self.object(c, dx: 7, dy: 6)
                default:
                    // Shapes: up, up swapped, down, down swapped (a NOT: up, down).
                    let down = kind == .not ? shape == 1 : shape >= 2
                    if down { plan.down.insert(i) }
                    if kind != .not, shape % 2 == 1 { plan.swapped.insert(i) }
                    plan.places[.part(i)] = Self.object(c, dx: 7, dy: down ? 12 : 4)
                }
            } else {
                let n = i - parts.count
                if shape == 1 { plan.flipped.insert(n) }
                plan.places[.node(n)] = Self.object(c, dx: 7, dy: 8)
            }
        }
        return plan
    }

    /// The room's wires' costs (screen units): stubs of 6, a wire turned
    /// back past its pin as 36 of length, a crossing as 30.
    private static let costs = CircuitPlacer.Costs(stub: 6, back: 36, crossing: 30)

    /// Object x and y (its sprite's corner) of a part whose centre is `c`,
    /// that corner `dx` screen units left of it and `dy` lines below.
    private static func object(_ c: CGPoint, dx: CGFloat, dy: CGFloat) -> (x: Int, y: Int) {
        (min(max(Int(((c.x - dx) / 2).rounded()), 0), 0xFF), min(max(Int((c.y - dy).rounded()), 0), 0xFF))
    }

    /// A part's shapes in the room (screen units from its centre, y up),
    /// as the lab's sprites have them (the wire ends by sprite, $158A/$15CA):
    /// a gate's body 7 × 16 with its input pins 6-8 lines below (upside
    /// down: above), output 0, inputs 1 and 2; a flip-flop's two halves side
    /// by side, outputs 0 and 1 on top, inputs 2 and 3 below; a chip's 8
    /// pins in stored order, 1-4 down the left, 8-5 down the right.
    private static func shapes(of kind: ChipProgram.Kind) -> CircuitPlacer.Item {
        func port(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> CircuitPlacer.Port {
            CircuitPlacer.Port(offset: CGVector(dx: x, dy: y), facing: CGVector(dx: dx, dy: dy))
        }
        let gate = CGSize(width: 22, height: 24)
        switch kind {
        case .flipFlop:
            return .init(shapes: [.init(size: CGSize(width: 24, height: 16),
                                        ports: [port(-8, 6, 0, 1), port(2, 6, 0, 1), port(-8, -7, 0, -1), port(2, -7, 0, -1)])])
        case .chip:
            let ys: [CGFloat] = [5, 0, -4, -8]
            return .init(shapes: [.init(size: CGSize(width: 14, height: 16),
                                        ports: (0 ..< 8).map { i in i < 4 ? port(-7, ys[i], -1, 0) : port(7, ys[i - 4], 1, 0) })])
        case .not:
            return .init(shapes: [.init(size: gate, ports: [port(-1, 10, 0, 1), port(-1, -11, 0, -1)]),
                                  .init(size: gate, ports: [port(-1, -11, 0, -1), port(-1, 10, 0, 1)])])
        default:
            let up = [port(-1, 10, 0, 1), port(-5, -11, 0, -1), port(3, -9, 0, -1)]
            let down = [port(-1, -11, 0, -1), port(3, 10, 0, 1), port(-5, 8, 0, 1)]
            return .init(shapes: [up, [up[0], up[2], up[1]], down, [down[0], down[2], down[1]]].map { .init(size: gate, ports: $0) })
        }
    }

    /// A node: input 0 in the middle (any way), outputs 1 and 2 on top and
    /// below, or the other way round.
    private static let nodeShapes: [CircuitPlacer.Shape] = {
        let size = CGSize(width: 14, height: 16)
        let input = CircuitPlacer.Port(offset: CGVector(dx: -1, dy: -1), facing: .zero)
        let top = CircuitPlacer.Port(offset: CGVector(dx: -1, dy: 6), facing: CGVector(dx: 0, dy: 1))
        let bottom = CircuitPlacer.Port(offset: CGVector(dx: -1, dy: -7), facing: CGVector(dx: 0, dy: -1))
        return [.init(size: size, ports: [input, top, bottom]), .init(size: size, ports: [input, bottom, top])]
    }()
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
