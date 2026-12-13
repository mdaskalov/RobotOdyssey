// Checks reverse burning (Natives/ReverseBurn.swift) in the v2.0 Innovation
// Lab, headless: the world built from the disks, its start-up run, the
// app's natives in.  For each test chip:
//
//   reverse: the chip's program written into chip 1 (object $E7), the chip
//            in the burner's socket, the empty prototype in its place, the
//            player on the button with a new press: the burner's tick
//            ($9345, by a JSR: its natives run) must start the prototype's
//            flashes (or fail, as told, with memory as it was and CHIP TOO
//            COMPLEX): its body in the burn's colours tick by tick
//            (BURNER_CHIP 1, BURN_FLASH's native, by the tick's JMP after
//            the first), pin 1 white, the prototype still empty; after the
//            last flash the circuit built in the prototype's room, chip 1
//            the burner's chip again, the prototype's pin 1 white and its
//            body the chips' colour;
//   burn:    an empty chip in the socket, a press: the
//            original burner burns the prototype; the program it makes must
//            be the test chip's (the same parts wired the same way, in any
//            order; parts that reach no output pin left out, as a burn
//            leaves them), the nested chips' too;
//   viewer:  the prototype as the Chips pane shows it
//            (`ReverseBurn.burnPrototype`, the burner's compile on a copy):
//            the burnt chip's program and pin directions, memory unchanged;
//   wipe:    the burnt chip wiped (`Machine.wipeChip`), a tick: empty,
//            length 11, pins unused; Wipe asked for the prototype
//            (`ChipSlot.prototypeID`), a tick: the prototype empty, the
//            toolbox's counts as before the reverse burn; then, the burnt
//            chip put in the prototype's room (it doesn't count), a reverse
//            burn again must build (or, too few empty chips left for the
//            nested ones, fail).
//
// Test chips: two made here (gates, a pin to a pin, fan-out; a flip-flop
// and a nested chip), Chip Design's NOT clock, Level 1's two chips; then
// Level 1's chip 2 with every other chip in use, which must fail.
// First BURN_FLASH: a burn of the empty prototype into the empty chip 1
// with the native and with it switched off, tick by tick: memory the same
// but for the stack page.
// With --png DIR the prototype's room is written there after each.
//
// Build and run with reverse_burn_check.sh.
import Apple2Kit
import CoreGraphics
import Foundation
import ImageIO
import MOS6502

func hex(_ v: Int, _ digits: Int = 4) -> String { String(format: "$%0\(digits)X", v) }

typealias IL = InnovationLab20Symbols
let lab = ReverseBurn.variant.symbols as! Lab20Symbols

/// The Innovation Lab running headless, its main loop's state between ticks.
final class Lab {
    let machine: Machine
    let phase: DrawPhase
    var apple: Apple2Machine { machine.apple }
    var cpu: CPU6502 { apple.cpu }

    init(_ world: World) throws {
        guard let phase = DrawPhase(in: world.mem, symbols: world.symbols) else { throw GameScreen.Failure.noMainLoop }
        self.phase = phase
        machine = Machine(memory: world.mem, bank1: world.bank1, variant: world.codeCheck?.variant)
        machine.stirRandom()
        cpu.sp = 0xFF
        try cpu.call(UInt16(GameSymbols.address(\.worldStart)), stopAt: [UInt16(phase.loopStart)], maxSteps: 2_000_000)
        machine.install(world.codeCheck?.natives ?? [])
    }

    subscript(_ s: KeyPath<Lab20Symbols, Byte>) -> Int {
        get { Int(cpu.mem[lab[keyPath: s].address]) }
        set { cpu.mem[lab[keyPath: s].address] = UInt8(newValue & 0xFF) }
    }

    subscript(_ s: KeyPath<Lab20Symbols, Table>, _ i: Int) -> Int {
        get { Int(cpu.mem[lab[keyPath: s].address + i]) }
        set { cpu.mem[lab[keyPath: s].address + i] = UInt8(newValue & 0xFF) }
    }

    subscript(il s: KeyPath<IL, Byte>) -> Int {
        get { Int(cpu.mem[IL.address(s)]) }
        set { cpu.mem[IL.address(s)] = UInt8(newValue & 0xFF) }
    }

    subscript(il s: KeyPath<IL, Table>, _ i: Int) -> Int {
        get { Int(cpu.mem[IL.address(s) + i]) }
        set { cpu.mem[IL.address(s) + i] = UInt8(newValue & 0xFF) }
    }

    func call(_ address: Int) throws {
        let sp = cpu.sp
        try apple.call(UInt16(address), maxSteps: 5_000_000)
        cpu.sp = sp
    }

    /// The burner's tick as the main loop calls it, by a JSR (its natives
    /// run): JSR, RTS at $0200 for the call, put back after.
    func tick() throws {
        let stub = 0x0200, saved = Array(cpu.mem[stub ..< stub + 4]), t = IL.address(\.burnerTick)
        cpu.mem.replaceSubrange(stub ..< stub + 4, with: [0x20, UInt8(t & 0xFF), UInt8(t >> 8), 0x60])
        defer { cpu.mem.replaceSubrange(stub ..< stub + 4, with: saved) }
        try call(stub)
    }

    /// The parts left in the toolbox: gates, flip-flops, nodes.
    var partsLeft: [Int] { [self[\.gatesLeft], self[\.flipFlopsLeft], self[\.nodesLeft]] }

    func page(_ chip: Int) -> Int { self[\.chipPages, chip] << 8 }

    /// Chip n's 1K.
    func bytes(_ chip: Int) -> [UInt8] {
        let page = page(chip)
        if page < 0xE000 { return Array(apple.languageCardRAM[page - 0xD000 ..< page - 0xD000 + ChipSlot.size]) }
        return Array(cpu.mem[page ..< page + ChipSlot.size])
    }

    func program(_ chip: Int) -> ChipProgram? { ChipParser.parse(bytes(chip)).program }

    /// Writes `code` into chip n with its pins' directions and length, as a burn leaves it.
    func write(_ code: [UInt8], directions: [UInt8], chip: Int) {
        let page = page(chip), bank = apple.languageCardBank
        if page < 0xE000 { apple.throwSwitch(0xC08B) }
        cpu.mem.replaceSubrange(page ..< page + code.count, with: code)
        if page < 0xE000, bank == 2 { apple.throwSwitch(0xC083) }
        let object = ChipSlot.firstObject + chip, base = self[\.chipPinBase, object]
        for i in 0 ..< 8 { self[\.chipPins, base + i] = Int(directions[i]) }
        self[il: \.chipLengthsLow, object] = code.count & 0xFF
        self[il: \.chipLengthsHigh, object] = code.count >> 8
    }

    func move(_ object: Int, room: Int, x: Int, y: Int) throws {
        self[\.currentObject] = object
        self[\.destinationRoom] = room
        try call(lab.setObjectRoom.address)
        self[\.objX, object] = x
        self[\.objY, object] = y
    }

    /// The objects in `room`'s list.
    func objects(in room: Int) -> [Int] {
        var list: [Int] = [], o = self[\.roomFirstObject, room]
        while o != World.noObject, list.count < 256 {
            list.append(o)
            o = self[\.objNext, o]
        }
        return list
    }

    var prototypeRoom: Int { self[\.objRoom, self[il: \.prototypePins, 0]] }

    /// The prototype (object 1) and its pins in their place in the Burner
    /// Room, chip `chip` in the socket, the player on the button, a new press;
    /// then the burner's tick.
    func pressBurn(chip: Int) throws {
        let burnerRoom = 6
        try move(1, room: burnerRoom, x: 0x18, y: 0x5C)
        try call(GameSymbols.address(\.moveLinkedObjects))
        try move(0, room: burnerRoom, x: 0x78, y: 0x18)
        try call(GameSymbols.address(\.moveLinkedObjects))
        let object = ChipSlot.firstObject + chip
        try move(object, room: burnerRoom, x: 0x58, y: 0x38)
        self[\.burnerChip] = object
        self[\.heldObject] = World.noObject
        self[\.grabState] = 1
        try tick()
    }

    /// The burner's ticks until its flashes are over.
    func flashesRunOut() throws {
        for _ in 0 ..< 10 where self[\.burnFlashes] != 0 {
            self[\.grabState] = 0
            try tick()
        }
    }

    func png(_ dir: URL, _ name: String) throws {
        let copy = machine.copy()
        let screen = try phase.draw(room: prototypeRoom, on: copy)
        guard let image = Screen.image(screen),
              let dest = CGImageDestinationCreateWithURL(dir.appending(path: name + ".png") as CFURL, "public.png" as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

// MARK: comparing programs

/// A program as a graph, for comparing two in any order of their parts:
/// each part (a nested chip by its own graph's signature) and the 8 pins,
/// and the wires between their ports.  Parts from which no wire reaches an
/// output pin are left out (a burn walks back from the output pins).
struct Circuit {
    struct Vertex: Hashable { let id: Int }
    struct Edge: Hashable {
        let from: Int, fromPort: String, to: Int, toPort: String
    }

    var labels: [Int: String] = [:]
    var edges: Set<Edge> = []

    init(_ chip: ChipProgram) {
        // Vertices: pins 0-7, parts by their id + 1000.
        for i in 0 ..< 8 { labels[i] = "pin\(i)" }
        var source: [Int: (Int, String)] = [:], destination: [Int: (Int, String)] = [:]
        for (i, b) in chip.pinBytes.enumerated() {
            source[b] = (i, "")
            destination[b] = (i, "")
        }
        for part in chip.parts where part.kind != .node {
            let v = 1000 + part.id
            switch part.kind {
            case .chip:
                labels[v] = "chip:" + Circuit(part.nested!).signature
                for (i, b) in part.nested!.pinBytes.enumerated() {
                    source[b] = (v, "p\(i)")
                    destination[b] = (v, "p\(i)")
                }
            case .flipFlop:
                labels[v] = "FF"
                for (k, b) in part.inputs.enumerated() { destination[b] = (v, "in\(k)") }
            case .not:
                labels[v] = "NOT"
                destination[part.inputs[0]] = (v, "in")
            default:
                labels[v] = part.kind.rawValue
                for b in part.inputs { destination[b] = (v, "in") }     // either input
            }
        }
        for part in chip.parts {
            let lists: [((Int, String)?, [Int])]
            switch part.kind {
            case .node: lists = [(source[part.inputs[0]], part.outputs[0])]
            case .chip: lists = []
            case .flipFlop: lists = [((1000 + part.id, "q0"), part.outputs[0]), ((1000 + part.id, "q1"), part.outputs[1])]
            default: lists = [((1000 + part.id, "out"), part.outputs[0])]
            }
            for (from, bytes) in lists {
                guard let from else { continue }
                for b in bytes {
                    let to = destination[b] ?? (-b, "?")
                    edges.insert(Edge(from: from.0, fromPort: from.1, to: to.0, toPort: to.1))
                }
            }
        }
        // Back from the output pins (those wired to).
        var kept = Set(edges.filter { $0.to < 8 && $0.to >= 0 }.map(\.to)), changed = true
        while changed {
            changed = false
            for e in edges where kept.contains(e.to) && !kept.contains(e.from) {
                kept.insert(e.from)
                changed = true
            }
        }
        labels = labels.filter { $0.key < 8 || kept.contains($0.key) }
        edges = edges.filter { kept.contains($0.from) && kept.contains($0.to) }
    }

    /// Each vertex's label refined by its wires' (Weisfeiler-Lehman), the
    /// pins named: the sorted signatures.
    var signature: String {
        var colour = labels
        for _ in 0 ... labels.count {
            var next: [Int: String] = [:]
            for (v, c) in colour {
                let outs = edges.filter { $0.from == v }.map { "\($0.fromPort)>\($0.toPort)\(colour[$0.to] ?? "?")" }.sorted()
                let ins = edges.filter { $0.to == v }.map { "\($0.toPort)<\($0.fromPort)\(colour[$0.from] ?? "?")" }.sorted()
                next[v] = String("\(c)|\(outs)|\(ins)".hashValue, radix: 36)
            }
            colour = next
        }
        return colour.values.sorted().joined(separator: ",")
    }

    var summary: String {
        let kinds = Dictionary(grouping: labels.values.filter { !$0.hasPrefix("pin") }, by: { $0.hasPrefix("chip:") ? "Chip" : $0 })
        return kinds.map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", ") + ", \(edges.count) wires"
    }
}

// MARK: test chips

struct TestChip {
    let name: String
    let code: [UInt8]
    let directions: [UInt8]
    var expectFailure = false
}

/// A program's pin directions as a burn gives them: inputs its nodes read, outputs its parts write.
func directions(of code: [UInt8]) -> [UInt8] {
    guard let p = ChipParser.parse(code).program else { return Array(repeating: 0, count: 8) }
    var d = [UInt8](repeating: 0, count: 8)
    for part in p.parts {
        if part.kind == .node, let i = p.pinBytes.firstIndex(of: part.inputs[0]) { d[i] = 1 }
        for list in part.outputs { for b in list { if let i = p.pinBytes.firstIndex(of: b) { d[i] = 2 } } }
    }
    return d
}

let pins: [UInt8] = Array(repeating: 0, count: 8)
/// Pins 1, 2 in: pin 8 = AND(1, 2), pin 7 = NOT 1, pin 6 = pin 2.
let gatesChip: [UInt8] = pins + [
    0x01, 0, 0, 0x00, 0x04, 0xFF,                       // 8: AND -> pin 8
    0x04, 0, 0x00, 0x05, 0xFF,                          // 14: NOT -> pin 7
    0x07, 0x00, 0x00, 0x00, 0x09, 0x00, 0x0F, 0xFF,     // 19: pin 1 -> AND.in0, NOT.in
    0x00, 0x01, 0x00, 0x0A, 0x00, 0x06, 0xFF,           // pin 2 -> AND.in1, pin 6
    0xFF,
]
/// Pins 1, 2 set and reset a flip-flop: its q0 to pin 8, q1 into a nested
/// NOT chip's pin 1, whose pin 8 goes to pin 7.
let flipFlopChip: [UInt8] = pins + [
    0x05, 0, 0, 1, 0, 0x00, 0x04, 0xFF, 0x00, 0x14, 0xFF,   // 8: FF -> pin 8; -> Chip1.pin1
    0x06,                                                   // 19: nested chip at 20
] + pins + [
    0x04, 0, 0x00, 0x04, 0xFF,                              // 28: NOT -> its pin 8
    0x07, 0x00, 0x00, 0x00, 0x09, 0xFF, 0xFF,               // 33: its pin 1 -> NOT.in
] + [
    0x07, 0x00, 0x00, 0x00, 0x09, 0xFF,                     // 40: pin 1 -> FF.in0
    0x00, 0x01, 0x00, 0x0A, 0xFF,                           // pin 2 -> FF.in1
    0x00, 0x18, 0x00, 0x05, 0xFF,                           // Chip1.pin8 -> pin 7
    0xFF,
]

@main
struct ReverseBurnCheck {
    static var failures = 0

    static func fail(_ s: String) {
        failures += 1
        print("  FAIL " + s)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        var args = Array(CommandLine.arguments.dropFirst())
        var pngDir: URL?
        if let i = args.firstIndex(of: "--png"), i + 1 < args.count {
            pngDir = URL(fileURLWithPath: args[i + 1])
            try FileManager.default.createDirectory(at: pngDir!, withIntermediateDirectories: true)
            args.removeSubrange(i ... i + 1)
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
            print("usage: reverse_burn_check [--png DIR] SIDE_A.dsk SIDE_B.dsk SIDE_C.dsk   (v2.0)")
            exit(2)
        }
        let worlds = WorldBuilder(disks: set).buildAll().worlds
        guard let labWorld = worlds.first(where: { $0.id == "lab" }) else { return fail("no Innovation Lab") }

        var tests = [TestChip(name: "gates", code: gatesChip, directions: directions(of: gatesChip)),
                     TestChip(name: "flip-flop", code: flipFlopChip, directions: directions(of: flipFlopChip))]
        for (id, chip) in [("chipdesign", 0), ("level1", 0), ("level1", 1)] {
            guard let w = worlds.first(where: { $0.id == id }), let slot = ChipSlot.all(in: w)?[chip],
                  let p = slot.program
            else { fail("\(id): no chip \(chip + 1)"); continue }
            let code = Array(slot.bytes[0 ..< p.length])
            tests.append(TestChip(name: "\(w.name), chip \(chip + 1)", code: code, directions: slot.directions.map(\.rawValue)))
        }
        // BURN_FLASH's native against the original.
        do {
            let native = try Lab(labWorld), original = try Lab(labWorld)
            original.apple.switchedOff = [ReverseBurn.flashName]
            var ticks = 0, differing: [Int] = []
            for l in [native, original] { try l.pressBurn(chip: 0) }
            repeat {
                ticks += 1
                differing = (0 ..< 0x10000).filter { native.cpu.mem[$0] != original.cpu.mem[$0] && !(0x0100 ..< 0x0200).contains($0) }
                if !differing.isEmpty || native[\.burnFlashes] == 0 { break }
                for l in [native, original] {
                    l[\.grabState] = 0
                    try l.tick()
                }
            } while ticks < 12
            print("BURN_FLASH: \(ticks) ticks, \(differing.count) bytes differ from the original's")
            if !differing.isEmpty { fail("BURN_FLASH differs: \(differing.prefix(16).map { hex($0) }.joined(separator: " "))") }
            if ticks < 8 { fail("BURN_FLASH: only \(ticks) ticks of flashes") }
        }

        if let last = tests.last { tests.append(TestChip(name: last.name + ", chips in use", code: last.code, directions: last.directions, expectFailure: true)) }

        for test in tests {
            print("\(test.name): \(test.code.count) bytes")
            let l = try Lab(labWorld)
            l.write(test.code, directions: test.directions, chip: 0)
            if test.expectFailure {
                for chip in 1 ..< ChipSlot.count { l.write(gatesChip, directions: directions(of: gatesChip), chip: chip) }
            }
            guard let original = l.program(0) else { fail("chip 1 not read back"); continue }
            let before = l.cpu.mem, partsLeft = l.partsLeft
            try l.pressBurn(chip: 0)
            let room = l.prototypeRoom, inRoom = l.objects(in: room)
            let pinsOnly = Set(inRoom) == Set((0 ..< 8).map { l[il: \.prototypePins, $0] })
            if test.expectFailure || l[il: \.burnError] != 0 {
                print("  reverse failed: burn error \(hex(l[il: \.burnError], 2)), \(inRoom.count) objects in the prototype")
                if !test.expectFailure { fail("the reverse burn failed") }
                if l[il: \.burnError] == 0 || !pinsOnly { fail("not as before: no error, or parts left") }
                let changed = (0x0800 ..< 0xC000).filter { before[$0] != l.cpu.mem[$0] && !(0x0100 ..< 0x0200).contains($0) }
                print("  bytes changed: \(changed.map { hex($0) }.joined(separator: " "))")
                continue
            }
            // The prototype flashes, its body in the burn's colours (the
            // first by BURN_FLASH's JSR, the rest by its JMP), pin 1 white,
            // and stays empty until the last flash.
            if !pinsOnly { fail("built before the flashes") }
            if l[\.burnFlashes] == 0 { fail("no flashes") }
            var seen: [Int] = []
            repeat {
                let bodyColours = ReverseBurn.body.map { l[\.objColour, $0] }
                seen.append(bodyColours[0])
                let expected = seen.count == 1 ? 5 : l[il: \.burnColours, l[\.burnFlashes]]
                if l[\.burnerChip] != ReverseBurn.prototype || bodyColours.contains(where: { $0 != expected })
                    || l[\.objColour, ReverseBurn.prototype] != 7 {
                    fail("the prototype's body doesn't flash: burner chip \(hex(l[\.burnerChip], 2)), body \(bodyColours) (\(expected) expected), pin 1 \(l[\.objColour, ReverseBurn.prototype])")
                    break
                }
                if Set(l.objects(in: room)) != Set(inRoom) { fail("the prototype changed while flashing"); break }
                l[\.grabState] = 0
                try l.tick()
            } while l[\.burnFlashes] != 0 && seen.count < 10
            print("  flashes: body \(seen)")
            if seen.count != 7 { fail("\(seen.count) flashes, 7 expected") }

            let built = l.objects(in: room)
            print("  built: \(built.count - 8) objects; gates left \(l[\.gatesLeft]), flip-flops \(l[\.flipFlopsLeft]), nodes \(l[\.nodesLeft])")
            if Set(built) == Set(inRoom) { fail("nothing built") }
            if l[\.burnerChip] != ChipSlot.firstObject || l[\.objColour, ReverseBurn.prototype] != 7
                || ReverseBurn.body.contains(where: { l[\.objColour, $0] != Int(ReverseBurn.chipColour) }) {
                fail("after the flashes: burner chip \(hex(l[\.burnerChip], 2)), prototype colour \(l[\.objColour, ReverseBurn.prototype]), "
                     + "body \(ReverseBurn.body.map { l[\.objColour, $0] })")
            }
            if l.program(0) != original { fail("chip 1 changed") }
            if let pngDir { try l.png(pngDir, test.name.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: ",", with: "")) }

            // Burn the prototype into an empty chip with the original code.
            guard let target = (1 ..< ChipSlot.count).last(where: { l.program($0)?.isEmpty == true })
            else { fail("no empty chip left to burn"); continue }
            try l.pressBurn(chip: target)
            try l.flashesRunOut()
            guard let burnt = l.program(target), l[il: \.burnError] == 0 else {
                fail("the burn failed (error \(hex(l[il: \.burnError], 2)))")
                continue
            }
            let a = Circuit(original), b = Circuit(burnt)
            print("  test chip: \(a.summary)")
            print("  burnt:     \(b.summary) (chip \(target + 1), \(burnt.length) bytes)")
            if a.signature != b.signature { fail("the burnt program differs") }
            let base = l[\.chipPinBase, ChipSlot.firstObject + target]
            let burntDirections = (0 ..< 8).map { UInt8(l[\.chipPins, base + $0]) }
            let used = (0 ..< 8).filter { i in test.directions[i] != 0 && a.edges.contains { $0.from == i || $0.to == i } }
            if used.contains(where: { burntDirections[$0] != test.directions[$0] }) {
                fail("pin directions \(burntDirections) for \(test.directions)")
            }

            // The prototype as the viewer shows it: what the burn made.
            let memory = l.cpu.mem, start = Date()
            let shown = ReverseBurn.burnPrototype(memory: l.cpu.mem, bank1: l.machine.bank1)
            let time = Date().timeIntervalSince(start) * 1000
            if l.cpu.mem != memory { fail("the viewer's burn changed memory") }
            if let shown, !shown.tooComplex, let program = ChipParser.parse(shown.bytes).program {
                print("  viewer:    \(Circuit(program).summary), \(program.length) bytes, " + String(format: "%.2f ms", time))
                if program != burnt { fail("the viewer's prototype differs from the burnt chip") }
                if shown.directions != burntDirections { fail("the viewer's pin directions \(shown.directions), burnt \(burntDirections)") }
            } else {
                fail("the viewer's burn failed: \(String(describing: shown))")
            }

            // The burnt chip wiped.
            l.machine.wipeChip = target
            try l.tick()
            if l.machine.wipeChip != nil { fail("the chip's wipe still asked") }
            let object = ChipSlot.firstObject + target
            if l.program(target)?.isEmpty != true || (0 ..< 8).contains(where: { l[\.chipPins, base + $0] != 0 })
                || l[il: \.chipLengthsLow, object] != 11 || l[il: \.chipLengthsHigh, object] != 0 {
                fail("chip \(target + 1) not empty after its wipe")
            }
            if l.program(0) != original { fail("chip 1 changed by chip \(target + 1)'s wipe") }

            // Wipe it, then build again with the burnt chip in the prototype's room.
            l.machine.wipeChip = ChipSlot.prototypeID
            try l.tick()
            let left = l.objects(in: l.prototypeRoom)
            print("  wiped: \(left.count - 8) objects left; gates left \(l[\.gatesLeft]), flip-flops \(l[\.flipFlopsLeft]), nodes \(l[\.nodesLeft])")
            if l.machine.wipeChip != nil { fail("the wipe still asked") }
            if !ReverseBurn.prototypeIsEmpty(l.cpu.mem) { fail("the prototype isn't empty after the wipe") }
            if l.partsLeft != partsLeft { fail("parts left \(l.partsLeft), before \(partsLeft)") }
            try l.move(ChipSlot.firstObject + target, room: l.prototypeRoom, x: 0x40, y: 0x60)
            if !ReverseBurn.prototypeIsEmpty(l.cpu.mem) { fail("a chip in the prototype counts") }
            // The nested chips the first one filled keep their programs: too few empty ones left, it must fail.
            let nested = original.parts.count { $0.kind == .chip }
            let empty = (1 ..< ChipSlot.count).count { l.program($0)?.isEmpty == true }
            try l.pressBurn(chip: 0)
            if l[il: \.burnError] == 0 { try l.flashesRunOut() }
            if nested > empty {
                print("  again: \(nested) nested chips, \(empty) empty left: burn error \(hex(l[il: \.burnError], 2))")
                if l[il: \.burnError] == 0 || !ReverseBurn.prototypeParts(l.cpu.mem).isEmpty { fail("built without the chips") }
            } else if l[il: \.burnError] != 0 || ReverseBurn.prototypeParts(l.cpu.mem).isEmpty {
                fail("no reverse burn after the wipe (error \(hex(l[il: \.burnError], 2)))")
            } else {
                print("  again: built \(ReverseBurn.prototypeParts(l.cpu.mem).count) parts")
            }
        }
        print("\(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }
}
