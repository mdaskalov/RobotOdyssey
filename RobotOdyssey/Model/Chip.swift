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
    /// What each byte is: "pin3", "Chip1.pin5", "AND2.in0", "FF1.state1".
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
                for (i, b) in inputs.enumerated() { self.name(b, "\(partName).in\(i)") }
                for (i, b) in state.enumerated() { self.name(b, "\(partName).state\(i)") }
                let (out0, end0) = try addresses(at: at + 5, base: start)
                let (out1, end1) = try addresses(at: end0, base: start)
                parts.append(.init(id: id, kind: kind, name: partName, inputs: inputs, state: state,
                                   outputs: [out0, out1], nested: nil))
                at = end1
            default:
                let inputs = kind == .not ? [at + 1] : [at + 1, at + 2]
                _ = try byte(inputs.last!)
                for (i, b) in inputs.enumerated() { self.name(b, "\(partName).in\(i)") }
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

    /// A chip's bytes and directions; `failure`: no program, that error.
    init(id: Int, address: Int, bytes: [UInt8], directions: [UInt8], failure: ChipError? = nil) {
        self.id = id
        self.address = address
        self.bytes = bytes
        self.directions = directions.map { Direction(rawValue: $0) ?? .unused }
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
        return (0 ..< count).map { n in
            let address = Int(world.mem[pages + n]) << 8
            let bytes: [UInt8]
            switch address {
            case 0xD000 ... 0xDC00: bytes = Array(world.bank1[address - 0xD000 ..< address - 0xD000 + size])
            case 0xE000 ... 0xEC00: bytes = Array(world.mem[address ..< address + size])
            default: bytes = []
            }
            return ChipSlot(id: n, address: address, bytes: bytes,
                            directions: Array(world.mem[table + 8 * n ..< table + 8 * n + 8]))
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

/// A line of a chip's listing (`ChipSlot.listing`), as the disassembler
/// prints it: a part with its inputs and outputs, each a byte with its value.
nonisolated struct ChipLine: Identifiable, Sendable {
    struct Token: Hashable, Sendable {
        let offset: Int
        let name: String
        let value: Int
    }

    enum Role: Sendable {
        case header, pin(ChipSlot.Direction?), part, end
    }

    let id: Int
    /// How deep in nested chips.
    let depth: Int
    let role: Role
    /// The part's (pins: PIN; a nested chip's header: its name).
    let partID: Int?
    let operation: String
    let inputs: [Token]
    let outputs: [[Token]]
    let note: String

    /// The line as Data/ro_chip_disasm.py prints it (`.` for its `_`).
    var text: String {
        let indent = String(repeating: "    ", count: depth)
        switch role {
        case .header: return indent + operation + " {"
        case .end: return indent + "}"
        default: break
        }
        var s = operation.padding(toLength: 10, withPad: " ", startingAt: 0) + " "
            + inputs.map { "\($0.name)<\($0.value)>" }.joined(separator: " ")
        if !outputs.isEmpty {
            s += " => " + outputs.map { "[" + $0.map { "\($0.name)<\($0.value)>" }.joined(separator: ", ") + "]" }
                .joined(separator: " ")
        }
        return indent + s + (note.isEmpty ? "" : " " + note)
    }
}

nonisolated extension ChipSlot {
    func token(_ offset: Int) -> ChipLine.Token { .init(offset: offset, name: name(offset), value: value(offset)) }

    /// The program as the disassembler lists it: the pins (with their
    /// directions, if the chip table has them), then each part in the order
    /// run, a nested chip's inside braces.
    func listing() -> [ChipLine] {
        guard let program else { return [] }
        var lines: [ChipLine] = []
        let known = directions.contains { $0 != .unused }
        func add(_ chip: ChipProgram, depth: Int) {
            for (i, b) in chip.pinBytes.enumerated() {
                let direction = depth == 0 && known ? directions[i] : nil
                if direction == .unused { continue }
                let note = direction.map { $0 == .input ? "in" : "out" } ?? ""
                lines.append(.init(id: lines.count, depth: depth, role: .pin(direction), partID: nil, operation: "PIN",
                                   inputs: [token(b)], outputs: [], note: note))
            }
            for p in chip.parts {
                if let nested = p.nested {
                    lines.append(.init(id: lines.count, depth: depth, role: .header, partID: p.id, operation: p.name,
                                       inputs: [], outputs: [], note: ""))
                    add(nested, depth: depth + 1)
                    lines.append(.init(id: lines.count, depth: depth, role: .end, partID: p.id, operation: "",
                                       inputs: [], outputs: [], note: ""))
                    continue
                }
                let operation = p.kind == .flipFlop ? "FF<\(p.state.map { "\(value($0))" }.joined())>" : p.kind.rawValue
                lines.append(.init(id: lines.count, depth: depth, role: .part, partID: p.id, operation: operation,
                                   inputs: p.inputs.map(token), outputs: p.outputs.map { $0.map(token) }, note: ""))
            }
        }
        add(program, depth: 0)
        return lines
    }
}
