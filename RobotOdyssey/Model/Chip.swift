import Apple2Kit
import Foundation

/// A chip's program (Docs/Engine.md, *Chips*): the PC version's CHP format,
/// which the Apple II keeps in memory.  8 pin bytes (pins 1-4, then 8-5),
/// then the parts in the order the engine runs them (CHIP_RUN): gates and
/// flip-flops whose inputs are bytes inside the program, nested chips (a
/// whole chip inline) and at the end the nodes, wires from a pin.  An
/// output is a list of offsets from the chip's start (to a pin byte or a
/// part's input byte).  Every byte is named here by where it is in the top
/// chip's bytes, so a nested chip's offsets are turned into those; its
/// value is that byte's (0 or 1).  Micah Dowty's disassembler
/// (Data/ro_chip_disasm.py) ported, with its names (AND1, FF2, Chip1…).
nonisolated struct ChipProgram: Hashable, Sendable {
    enum Kind: String, Sendable {
        case and = "AND", or = "OR", xor = "XOR", not = "NOT", flipFlop = "FF", chip = "Chip", node = "Node"

        /// The opcode of the part (a node has none: it is a list in opcode 7's).
        init?(opcode: UInt8) {
            switch opcode {
            case 1: self = .and
            case 2: self = .or
            case 3: self = .xor
            case 4: self = .not
            case 5: self = .flipFlop
            case 6: self = .chip
            default: return nil
            }
        }

        var isGate: Bool { self == .and || self == .or || self == .xor || self == .not }
    }

    struct Part: Hashable, Sendable, Identifiable {
        /// Where it starts in the top chip's bytes: its opcode, a node its list.
        let id: Int
        let kind: Kind
        /// AND1, FF2, Chip1, Node3: numbered by kind through the whole chip.
        let name: String
        /// The bytes it reads: a gate's or a flip-flop's inputs, a node's
        /// source (a pin of its chip or of a chip nested in it).
        let inputs: [Int]
        /// A flip-flop's two halves' state.
        let state: [Int]
        /// Where each output goes: a flip-flop's two halves, a gate's one, a
        /// node's destinations.
        let outputs: [[Int]]
        /// A nested chip's program.
        let nested: ChipProgram?
    }

    /// Where the chip starts in the top chip's bytes (0 for the top chip).
    let start: Int
    let name: String
    /// Its bytes: the pins to the end of its node lists.
    let length: Int
    let parts: [Part]

    /// The pins' bytes in the order stored: pins 1-4, then 8-5.
    var pinBytes: [Int] { (0 ..< 8).map { start + $0 } }

    /// The pin stored at `index` (0-7): pins 1-4, then 8-5.
    static func pinNumber(storedAt index: Int) -> Int { index < 4 ? index + 1 : 12 - index }

    /// Where pin `number` (1-8) is stored.
    static func storedIndex(ofPin number: Int) -> Int { number <= 4 ? number - 1 : 12 - number }

    /// The empty chip CLEAR_CHIPS leaves: no part.
    var isEmpty: Bool { parts.isEmpty }

    /// The parts of every kind but nodes, nested chips' too, by kind.
    var census: [(kind: Kind, count: Int)] {
        var counts: [Kind: Int] = [:]
        func add(_ chip: ChipProgram) {
            for p in chip.parts where p.kind != .node {
                counts[p.kind, default: 0] += 1
                if let n = p.nested { add(n) }
            }
        }
        add(self)
        return [Kind.flipFlop, .and, .or, .xor, .not, .chip].compactMap { k in counts[k].map { (k, $0) } }
    }
}

/// Why a chip's bytes are no program.
nonisolated enum ChipError: Error, CustomStringConvertible {
    case unknownOpcode(UInt8, at: Int)
    case pastEnd(at: Int)
    case tooDeep(at: Int)
    /// The prototype: a burn of it would fail (BURN_ERROR).
    case tooComplex

    var description: String {
        switch self {
        case .tooComplex: "a burn would fail: CHIP TOO COMPLEX (longer than $3DF bytes)"
        case .unknownOpcode(let op, let at): String(format: "unknown opcode $%02X at +$%03X", op, at)
        case .pastEnd(let at): String(format: "no end before +$%03X", at)
        case .tooDeep(let at): String(format: "chips nested too deep at +$%03X", at)
        }
    }
}

/// Reads a chip's program and names its bytes.
nonisolated struct ChipParser {
    let bytes: [UInt8]
    /// What each byte is: "pin3", "Chip1.pin5", "AND2.in1", "NOT1.in", "FF1.state2";
    /// a part's inputs and a flip-flop's halves counted from 1.
    private(set) var names: [Int: String] = [:]
    private var counts: [ChipProgram.Kind: Int] = [:]

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The chip at offset 0, with every byte it names.
    static func parse(_ bytes: [UInt8]) -> (program: ChipProgram?, names: [Int: String], error: ChipError?) {
        var parser = ChipParser(bytes: bytes)
        do {
            let program = try parser.chip(at: 0, name: "", depth: 0)
            return (program, parser.names, nil)
        } catch let error as ChipError {
            return (nil, parser.names, error)
        } catch {
            return (nil, parser.names, nil)
        }
    }

    private mutating func next(_ kind: ChipProgram.Kind) -> String {
        counts[kind, default: 0] += 1
        return "\(kind.rawValue)\(counts[kind]!)"
    }

    private func byte(_ at: Int) throws -> UInt8 {
        guard at < bytes.count else { throw ChipError.pastEnd(at: at) }
        return bytes[at]
    }

    /// A list of 16-bit big-endian offsets from `base`, ended by $FF: the
    /// bytes it names, and where the list ends.
    private func addresses(at offset: Int, base: Int) throws -> ([Int], Int) {
        var list: [Int] = [], at = offset
        while try byte(at) != 0xFF {
            list.append(base + (Int(try byte(at)) << 8 | Int(try byte(at + 1))))
            at += 2
        }
        return (list, at + 1)
    }

    private mutating func name(_ byte: Int, _ name: String) {
        if names[byte] == nil { names[byte] = name }
    }

    /// The chip at `start`, its pins named with `name` ("" the top chip).
    mutating func chip(at start: Int, name: String, depth: Int) throws -> ChipProgram {
        guard depth < 16 else { throw ChipError.tooDeep(at: start) }
        let prefix = name.isEmpty ? "" : name + "."
        for i in 0 ..< 8 { self.name(start + i, "\(prefix)pin\(ChipProgram.pinNumber(storedAt: i))") }
        var parts: [ChipProgram.Part] = []
        var at = start + 8
        while true {
            let opcode = try byte(at)
            if opcode == 7 {
                at += 1
                while true {
                    let (list, end) = try addresses(at: at, base: start)
                    guard let source = list.first else {
                        at = end
                        break
                    }
                    parts.append(.init(id: at, kind: .node, name: next(.node), inputs: [source], state: [],
                                       outputs: [Array(list.dropFirst())], nested: nil))
                    at = end
                }
                return ChipProgram(start: start, name: name, length: at - start, parts: parts)
            }
            guard let kind = ChipProgram.Kind(opcode: opcode) else { throw ChipError.unknownOpcode(opcode, at: at) }
            let id = at, partName = next(kind)
            switch kind {
            case .chip:
                let nested = try chip(at: at + 1, name: partName, depth: depth + 1)
                parts.append(.init(id: id, kind: kind, name: partName, inputs: [], state: [], outputs: [], nested: nested))
                at += 1 + nested.length
            case .flipFlop:
                let inputs = [at + 1, at + 2], state = [at + 3, at + 4]
                _ = try byte(at + 4)
                for (i, b) in inputs.enumerated() { self.name(b, "\(partName).in\(i + 1)") }
                for (i, b) in state.enumerated() { self.name(b, "\(partName).state\(i + 1)") }
                let (out0, end0) = try addresses(at: at + 5, base: start)
                let (out1, end1) = try addresses(at: end0, base: start)
                parts.append(.init(id: id, kind: kind, name: partName, inputs: inputs, state: state,
                                   outputs: [out0, out1], nested: nil))
                at = end1
            default:
                let inputs = kind == .not ? [at + 1] : [at + 1, at + 2]
                _ = try byte(inputs.last!)
                for (i, b) in inputs.enumerated() { self.name(b, "\(partName).in" + (kind == .not ? "" : "\(i + 1)")) }
                let (outs, end) = try addresses(at: inputs.last! + 1, base: start)
                parts.append(.init(id: id, kind: kind, name: partName, inputs: inputs, state: [], outputs: [outs], nested: nil))
                at = end
            }
        }
    }
}

/// One of the 8 chips as the world has them: its program's 1K, read where
/// `ChipSymbols.chipPages` says (chips 0-3 in bank 1), and its pins'
/// directions (the chip table, `GameSymbols.chipPins`).
nonisolated struct ChipSlot: Identifiable, Sendable {
    static let count = 8
    static let size = 0x400
    /// The chips' objects: chip n is object $E7 + n.
    static let firstObject = 0xE7
    /// The Innovation Lab's prototype, after the 8 chips (`prototype(in:)`).
    static let prototypeID = 8

    enum Direction: UInt8, Sendable {
        case unused = 0, input = 1, output = 2
    }

    let id: Int
    let address: Int
    let bytes: [UInt8]
    /// By stored index (pins 1-4, 8-5); all unused: not known (the table zero).
    let directions: [Direction]
    /// By stored index: a wire on the chip object's pin (CHIP_PIN_OBJECTS);
    /// all false for the prototype.  An input pin without one keeps the
    /// byte written to it (CHIP_PINS_UPDATE).
    let wired: [Bool]
    let program: ChipProgram?
    let names: [Int: String]
    let error: ChipError?

    var isPrototype: Bool { id == Self.prototypeID }
    /// Its object: the prototype's its pin 1, which the rest follows.
    var object: Int { isPrototype ? ReverseBurn.prototype : Self.firstObject + id }
    /// Its number as shown: 1-8.
    var number: Int { id + 1 }
    /// "Chip 3", "Prototype".
    var title: String { isPrototype ? "Prototype" : "Chip \(number)" }
    var isEmpty: Bool { program?.isEmpty ?? false }

    /// The value of the byte at `offset` (0 or 1; anything but 0 is on).
    func value(_ offset: Int) -> Int { offset < bytes.count && bytes[offset] != 0 ? 1 : 0 }

    /// What the byte at `offset` is, else its offset.
    func name(_ offset: Int) -> String { names[offset] ?? String(format: "+$%03X", offset) }

    /// A chip's bytes, directions and wires; `failure`: no program, that error.
    init(id: Int, address: Int, bytes: [UInt8], directions: [UInt8], wired: [Bool] = Array(repeating: false, count: 8),
         failure: ChipError? = nil) {
        self.id = id
        self.address = address
        self.bytes = bytes
        self.directions = directions.map { Direction(rawValue: $0) ?? .unused }
        self.wired = wired
        if let failure {
            (program, names, error) = (nil, [:], failure)
        } else {
            let parsed = ChipParser.parse(bytes)
            (program, names, error) = (parsed.program, parsed.names, parsed.error)
        }
    }

    /// Chip `id` of `world`, the prototype's too (`prototypeID`).
    static func slot(_ id: Int, in world: World) -> ChipSlot? {
        id == prototypeID ? prototype(in: world) : all(in: world).flatMap { (0 ..< count).contains(id) ? $0[id] : nil }
    }

    /// The Innovation Lab's prototype as a chip: what a burn of it would
    /// make now (`ReverseBurn.burnPrototype`, the burner's own compile on a
    /// copy), its address 0; nil in other worlds.  The last world's kept:
    /// the panes ask for it many times a frame.
    static func prototype(in world: World) -> ChipSlot? {
        guard world.symbols is any ChipSymbols else { return nil }
        return PrototypeCache.shared.slot(mem: world.mem, bank1: world.bank1) {
            guard let burnt = ReverseBurn.burnPrototype(memory: world.mem, bank1: world.bank1) else { return nil }
            return ChipSlot(id: prototypeID, address: 0, bytes: burnt.bytes, directions: burnt.directions,
                            failure: burnt.tooComplex ? .tooComplex : nil)
        }
    }

    /// The world's chips, if its engine's map knows where they are
    /// (`ChipSymbols`); nil otherwise.
    static func all(in world: World) -> [ChipSlot]? {
        guard let map = world.symbols as? any ChipSymbols else { return nil }
        let pages = map.chipPages.address, table = GameSymbols.address(\.chipPins)
        let pinBase = map.chipPinBase.address, pinObjects = map.chipPinObjects.address
        return (0 ..< count).map { n in
            let address = Int(world.mem[pages + n]) << 8
            let wires = pinObjects + Int(world.mem[pinBase + firstObject + n])
            let bytes: [UInt8]
            switch address {
            case 0xD000 ... 0xDC00: bytes = Array(world.bank1[address - 0xD000 ..< address - 0xD000 + size])
            case 0xE000 ... 0xEC00: bytes = Array(world.mem[address ..< address + size])
            default: bytes = []
            }
            return ChipSlot(id: n, address: address, bytes: bytes,
                            directions: Array(world.mem[table + 8 * n ..< table + 8 * n + 8]),
                            wired: (0 ..< 8).map { world.mem[wires + $0] != 0 })
        }
    }
}

/// The prototype's last burn (`ChipSlot.prototype`), by the memory it was made from.
nonisolated private final class PrototypeCache: @unchecked Sendable {
    static let shared = PrototypeCache()
    private let lock = NSLock()
    private var last: (mem: [UInt8], bank1: [UInt8], slot: ChipSlot?)?

    func slot(mem: [UInt8], bank1: [UInt8], make: () -> ChipSlot?) -> ChipSlot? {
        lock.lock()
        defer { lock.unlock() }
        if let last, last.mem == mem, last.bank1 == bank1 { return last.slot }
        let slot = make()
        last = (mem, bank1, slot)
        return slot
    }
}

/// A line of a chip's description (`ChipSlot.listing`): JSON-like, in
/// pieces each shown its way (a name lit by its byte's value).
nonisolated struct ChipLine: Identifiable, Sendable {
    enum Piece: Hashable, Sendable {
        /// An entry's key: a part's name, a pin ("in1", "out3"), lit by its
        /// value (a part's output, a flip-flop's half 1); the chip's title,
        /// a nested chip's name, "wiring": nil.
        case key(String, Int?)
        /// A port: "in1", "in", "out", "out2".
        case field(String)
        /// Braces, commas, colons.
        case mark(String)
        /// What writes a byte or where it goes, by name, lit by the byte's value.
        case name(String, Int)

        var text: String {
            switch self {
            case .key(let s, _), .field(let s), .mark(let s), .name(let s, _): s
            }
        }
    }

    let id: Int
    let depth: Int
    /// What it is about: a part (its id; every line of its entry, a nested
    /// chip's opening and closing lines) or a pin (its byte); nil: the
    /// braces around, "wiring".
    let item: Int?
    /// It is `item`'s first line.
    let opens: Bool
    /// The entries (parts' ids, pins' bytes) whose note in the schematic
    /// shows it: a part's lines, a nested chip's head with its pins.
    let notes: [Int]
    var pieces: [Piece]

    /// The line as plain text, indented.
    var text: String { String(repeating: "  ", count: depth) + pieces.map(\.text).joined() }
}

nonisolated extension Array where Element == ChipLine {
    /// The lines of each entry's note in the schematic (`ChipLine.notes`).
    var notes: [Int: [ChipLine]] {
        var out: [Int: [ChipLine]] = [:]
        for line in self { for id in line.notes { out[id, default: []].append(line) } }
        return out
    }
}

nonisolated extension ChipSlot {
    /// A part's output now, by its inputs' values; a flip-flop's half 1.
    func output(of part: ChipProgram.Part) -> Int {
        let v = part.inputs.map(value)
        switch part.kind {
        case .and: return v[0] & v[1]
        case .or: return v[0] | v[1]
        case .xor: return v[0] ^ v[1]
        case .not: return 1 - v[0]
        case .flipFlop: return value(part.state[0])
        default: return 0
        }
    }

    /// The program described, JSON-like, a nested chip the same way as the
    /// chip around it:
    ///
    ///     Chip 1: {
    ///       wiring: {
    ///         in1
    ///         out3
    ///       }
    ///       AND1: {
    ///         in1: in1
    ///         in2: FF1.out2
    ///         out: Chip1.in1
    ///       }
    ///       FF1: {
    ///         in1: in1
    ///         out1: out3
    ///         out2: AND1.in2
    ///       }
    ///       Chip1: {
    ///         wiring: {
    ///           in1: AND1
    ///           …
    ///
    /// First the wiring, the chip seen from outside: the pins used, each a
    /// key that says its direction and number (in or out by the chip
    /// table, else by how they are used), lit by its
    /// value; a nested chip's with what connects it outside (an input: what
    /// writes it, an output: where it goes), the top chip's alone (its
    /// wires are the room's).  Then the parts in the order run, each name
    /// lit by its output (a flip-flop's by half 1), a line for each input
    /// by what writes it – a part ("AND2"), a flip-flop's half ("FF1.out1"),
    /// a pin ("in1"), a nested chip's ("Chip1.in5") – lit by its value,
    /// and one for each output with where it goes; inputs with nothing
    /// writing them and outputs going nowhere left out.  A gate's inputs
    /// are in1 and in2 (NOT's in), its output out; a flip-flop's halves
    /// out1 and out2.  A pin is named everywhere as in its chip's wiring,
    /// by its direction and number ("out7", "Chip3.in5"); an unused one
    /// "pin<n>".  No values in figures: the
    /// colours are them.  The nodes (the wires from a pin) are no entries:
    /// they are the inputs' sources and the outputs' destinations.  The
    /// names are the parser's, unique through the chip.
    func listing() -> [ChipLine] {
        guard let program else { return [] }
        typealias Piece = ChipLine.Piece
        /// What writes a byte: a part's output (its name) or a node (the byte it copies).
        enum Writer { case part(String), byte(Int) }
        // What writes each byte and where each byte a node reads goes, by
        // the chip (its start) the part or node is in.
        var writers: [Int: [(scope: Int, writer: Writer)]] = [:], copies: [Int: [(scope: Int, byte: Int)]] = [:]
        func collect(_ chip: ChipProgram) {
            for p in chip.parts {
                switch p.kind {
                case .node:
                    for d in p.outputs[0] {
                        writers[d, default: []].append((chip.start, .byte(p.inputs[0])))
                        copies[p.inputs[0], default: []].append((chip.start, d))
                    }
                case .chip:
                    if let nested = p.nested { collect(nested) }
                default:
                    for (k, list) in p.outputs.enumerated() {
                        for d in list {
                            writers[d, default: []].append((chip.start, .part(p.kind == .flipFlop ? "\(p.name).out\(k + 1)" : p.name)))
                        }
                    }
                }
            }
        }
        collect(program)

        // Each chip's pins used, by byte: an input (true) or an output, by
        // the chip table (the top chip's, if known), else by how it is used.
        var pinInputs: [Int: Bool] = [:], pinNames: [Int: String] = [:]
        func direct(_ chip: ChipProgram) {
            // The pins this chip's own nodes read and its parts and nodes write.
            var reads = Set<Int>(), writes = Set<Int>()
            for p in chip.parts {
                if let nested = p.nested { direct(nested); continue }
                if p.kind == .node { reads.insert(p.inputs[0]) }
                p.outputs.forEach { writes.formUnion($0) }
            }
            let known = chip.start == 0 && directions.contains { $0 != .unused }
            for number in 1 ... 8 {
                let index = ChipProgram.storedIndex(ofPin: number), b = chip.start + index
                let input: Bool? = if known {
                    directions[index] == .input ? true : directions[index] == .output ? false : nil
                } else if reads.contains(b) {
                    true
                } else if writes.contains(b) {
                    false
                } else if writers[b] != nil {
                    true
                } else {
                    copies[b] != nil ? false : nil
                }
                guard let input else { continue }
                pinInputs[b] = input
                pinNames[b] = (chip.name.isEmpty ? "" : chip.name + ".") + "\(input ? "in" : "out")\(number)"
            }
        }
        direct(program)

        var lines: [ChipLine] = []
        func line(_ depth: Int, _ item: Int?, opens: Bool = false, notes: [Int], _ pieces: [Piece]) {
            lines.append(ChipLine(id: lines.count, depth: depth, item: item, opens: opens, notes: notes, pieces: pieces))
        }
        /// Byte `byte`'s name as seen inside the chip named `scope` ("" the top
        /// one); a pin's by its direction ("out7", "Chip3.in5").
        func local(_ byte: Int, in scope: String) -> String {
            let n = pinNames[byte] ?? name(byte)
            return !scope.isEmpty && n.hasPrefix(scope + ".") ? String(n.dropFirst(scope.count + 1)) : n
        }
        /// What writes `byte` (from parts and nodes in the chip at `start`, or not), seen in `scope`.
        func sources(_ byte: Int, from start: Int, inside: Bool, in scope: String) -> [Piece] {
            let names = (writers[byte] ?? []).filter { ($0.scope == start) == inside }.map { w in
                switch w.writer {
                case .part(let s): s
                case .byte(let b): local(b, in: scope)
                }
            }
            return names.isEmpty ? [] : [.name(names.joined(separator: " | "), value(byte))]
        }
        func targets(_ bytes: [Int], in scope: String) -> [Piece] {
            bytes.enumerated().flatMap { i, b in (i > 0 ? [Piece.mark(", ")] : []) + [.name(local(b, in: scope), value(b))] }
        }

        /// `chip`, named `scope` inside, in the one named `outer`; `notes`: the entries its head is in.
        func describe(_ chip: ChipProgram, depth: Int, outer: String, notes: [Int]) {
            let scope = chip.name
            var pins: [(byte: Int, pieces: [Piece])] = []
            for number in 1 ... 8 {
                let b = chip.start + ChipProgram.storedIndex(ofPin: number)
                guard let input = pinInputs[b] else { continue }
                var pieces: [Piece] = [.key("\(input ? "in" : "out")\(number)", value(b))]
                if chip.start != 0 {
                    // Only what connects it outside, seen from there.
                    let outside = input
                        ? sources(b, from: chip.start, inside: false, in: outer)
                        : targets((copies[b] ?? []).filter { $0.scope != chip.start }.map(\.byte), in: outer)
                    if !outside.isEmpty { pieces += [.mark(": ")] + outside }
                }
                pins.append((b, pieces))
            }
            if !pins.isEmpty {
                line(depth, nil, notes: notes, [.key("wiring", nil), .mark(": {")])
                for pin in pins { line(depth + 1, pin.byte, opens: true, notes: notes + [pin.byte], pin.pieces) }
                line(depth, nil, notes: notes, [.mark("}")])
            }
            for p in chip.parts where p.kind != .node {
                if let nested = p.nested {
                    line(depth, p.id, opens: true, notes: [p.id], [.key(p.name, nil), .mark(": {")])
                    describe(nested, depth: depth + 1, outer: scope, notes: [p.id])
                    line(depth, p.id, notes: [p.id], [.mark("}")])
                    continue
                }
                var fields: [[Piece]] = []
                for (i, b) in p.inputs.enumerated() {
                    let from = sources(b, from: chip.start, inside: true, in: scope)
                    if !from.isEmpty { fields.append([.field(p.kind == .not ? "in" : "in\(i + 1)"), .mark(": ")] + from) }
                }
                for (k, list) in p.outputs.enumerated() where !list.isEmpty {
                    fields.append([.field(p.kind == .flipFlop ? "out\(k + 1)" : "out"), .mark(": ")] + targets(list, in: scope))
                }
                let key: [Piece] = [.key(p.name, output(of: p)), .mark(": {")]
                guard !fields.isEmpty else {
                    line(depth, p.id, opens: true, notes: [p.id], key + [.mark("}")])
                    continue
                }
                line(depth, p.id, opens: true, notes: [p.id], key)
                for f in fields { line(depth + 1, p.id, notes: [p.id], f) }
                line(depth, p.id, notes: [p.id], [.mark("}")])
            }
        }
        line(0, nil, notes: [], [.key(title, nil), .mark(": {")])
        describe(program, depth: 1, outer: "", notes: [])
        line(0, nil, notes: [], [.mark("}")])
        return lines
    }
}
