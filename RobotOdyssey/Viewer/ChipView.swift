import SwiftUI

/// What the chip view shows: the schematic, the listing or both.
enum ChipViewMode: String, CaseIterable, Identifiable {
    case schematic = "Schematic", listing = "Listing", both = "Both"
    var id: String { rawValue }
}

/// The colours of the chip views: a byte on as the game's hot wires
/// (orange), off grey, on a dark board like the game's screen.
enum ChipColours {
    static let on = Color.orange
    static let off = Color(white: 0.42)
    static let board = Color(white: 0.09)
    static let line = Color(white: 0.85)
    static let body = Color(white: 0.17)
    static let label = Color(white: 0.62)
    static func of(_ value: Int) -> Color { value != 0 ? on : off }
}

nonisolated extension ChipSlot {
    /// "1-2 in, 3-8 out" by the chip table; "" if it doesn't say.
    var directionText: String {
        func runs(_ numbers: [Int]) -> String {
            var out: [String] = [], i = 0
            while i < numbers.count {
                var j = i
                while j + 1 < numbers.count && numbers[j + 1] == numbers[j] + 1 { j += 1 }
                out.append(j > i ? "\(numbers[i])-\(numbers[j])" : "\(numbers[i])")
                i = j + 1
            }
            return out.joined(separator: ", ")
        }
        return [(Direction.input, "in"), (.output, "out")].compactMap { d, word in
            let pins = (1 ... 8).filter { directions[ChipProgram.storedIndex(ofPin: $0)] == d }
            return pins.isEmpty ? nil : runs(pins) + " " + word
        }.joined(separator: ", ")
    }

    /// The nested chips (their parts' ids) around the part `id`, outermost first.
    func path(to id: Int) -> [Int]? {
        func find(_ chip: ChipProgram, _ path: [Int]) -> [Int]? {
            for p in chip.parts {
                if p.id == id { return path }
                if let n = p.nested, let found = find(n, path + [p.id]) { return found }
            }
            return nil
        }
        return program.flatMap { find($0, []) }
    }
}

/// A chip as a DIP package for the lists: pins 1-4 down the left, 8-5 down
/// the right, each in its value's colour (faint if the chip table has it
/// unused).
struct ChipPackage: View {
    let chip: ChipSlot

    var body: some View {
        Canvas { ctx, size in
            let body = CGRect(x: 7, y: 1, width: size.width - 14, height: size.height - 2)
            ctx.fill(Path(roundedRect: body, cornerRadius: 3), with: .color(chip.isEmpty ? Color(white: 0.3) : ChipColours.body))
            ctx.stroke(Path(roundedRect: body, cornerRadius: 3), with: .color(Color(white: 0.5)), lineWidth: 0.5)
            var notch = Path()
            notch.addArc(center: CGPoint(x: body.midX, y: body.minY), radius: 3.5,
                         startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            ctx.stroke(notch, with: .color(Color(white: 0.6)), lineWidth: 0.8)
            let known = chip.directions.contains { $0 != .unused }
            for i in 0 ..< 8 {
                let row = CGFloat(i % 4), left = i < 4
                let y = body.minY + (row + 0.5) * body.height / 4
                let rect = CGRect(x: left ? 1 : body.maxX, y: y - 2, width: 6, height: 4)
                let used = !known || chip.directions[i] != .unused
                let colour = used ? ChipColours.of(chip.value(i)) : Color(white: 0.4).opacity(0.35)
                ctx.fill(Path(rect), with: .color(colour))
            }
        }
    }
}

/// What is inside the chip chosen in the details' Chips (`ViewerModel.shownChip`),
/// in place of the room: a schematic laid out from its program
/// (`ChipLayout`), its listing (`ChipSlot.listing`), or both, the values as
/// the game has them now.  A nested chip opens with a click; the path to it
/// is above (with a back button), with the chip's address and pins.  Parts
/// and pins can be dragged (`ViewerModel.chipMoves`).
struct ChipView: View {
    var model: ViewerModel
    let world: World
    let chip: Int
    /// The nested chips opened (their parts' ids), outermost first.
    @State private var path: [Int] = []
    /// The part chosen (in the schematic or the listing) and the one under the pointer.
    @State private var chosen: Int?
    @State private var hovered: Int?
    @State private var layouts = ChipLayoutCache()
    @State private var zoom = 1.0
    @AppStorage("chipViewMode") private var mode = ChipViewMode.schematic

    var body: some View {
        let slot = ChipSlot.slot(chip, in: model.contents(world).world)
        VStack(spacing: 0) {
            header(slot)
            Divider()
            Group {
                if let slot, let program = slot.program, !program.isEmpty {
                    content(slot, program)
                } else {
                    message(slot)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.background)
        .onChange(of: chip) {
            path = []
            chosen = nil
        }
    }

    // MARK: header

    private func header(_ slot: ChipSlot?) -> some View {
        HStack(spacing: 6) {
            Button("Back", systemImage: "chevron.left") { open(Array(path.dropLast())) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(path.isEmpty)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back to the chip around this one (⌘[)")
            Button(title(slot)) { open([]) }
                .buttonStyle(.borderless)
                .fontWeight(path.isEmpty ? .semibold : .regular)
            ForEach(Array(names(slot).enumerated()), id: \.offset) { i, name in
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                Button(name) { open(Array(path.prefix(i + 1))) }
                    .buttonStyle(.borderless)
                    .fontWeight(i == path.count - 1 ? .semibold : .regular)
            }
            if let slot {
                Text(info(slot)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if mode != .listing {
                Button("Arrange Again", systemImage: "arrow.counterclockwise") { model.chipMoves[level(slot)] = nil }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .disabled(model.chipMoves[level(slot)]?.isEmpty ?? true)
                    .help("Put the parts and pins you moved back where the layout has them")
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = max(zoom / 1.25, 0.4) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = min(zoom * 1.25, 4) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            Picker("Show", selection: $mode) {
                ForEach(ChipViewMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            Button("Back to the Room", systemImage: "xmark") { model.selectedChip = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Show the room again")
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    /// The nested chips' names along `path`.
    private func names(_ slot: ChipSlot?) -> [String] {
        var chip = slot?.program, out: [String] = []
        for id in path {
            guard let part = chip?.parts.first(where: { $0.id == id }) else { break }
            out.append(part.name)
            chip = part.nested
        }
        return out
    }

    private func title(_ slot: ChipSlot?) -> String {
        slot?.title ?? (chip == ChipSlot.prototypeID ? "Prototype" : "Chip \(chip + 1)")
    }

    private func info(_ slot: ChipSlot) -> String {
        var s = slot.isPrototype ? "burnt now" : String(format: "$%04X", slot.address)
        if let p = slot.program { s += (s.isEmpty ? "" : " · ") + "\(p.length) bytes" }
        let pins = slot.directionText
        return s + (pins.isEmpty ? "" : " · pins " + pins)
    }

    /// The chip at `path` (a path the program no longer has: the top one).
    private func level(_ program: ChipProgram) -> ChipProgram {
        path.reduce(Optional(program)) { chip, id in chip?.parts.first { $0.id == id }?.nested } ?? program
    }

    private func level(_ slot: ChipSlot?) -> ChipProgram {
        slot?.program.map(level) ?? ChipProgram(start: 0, name: "", length: 0, parts: [])
    }

    private func open(_ path: [Int]) {
        self.path = path
        chosen = nil
        hovered = nil
    }

    // MARK: content

    @ViewBuilder
    private func content(_ slot: ChipSlot, _ program: ChipProgram) -> some View {
        let level = level(program)
        let lines = slot.listing()
        switch mode {
        case .schematic:
            schematic(slot, level, lines)
        case .listing:
            ChipListing(slot: slot, lines: lines, chosen: chosen) { choose($0, in: slot) }
        case .both:
            HStack(spacing: 0) {
                schematic(slot, level, lines)
                Divider()
                ChipListing(slot: slot, lines: lines, chosen: chosen) { choose($0, in: slot) }
                    .frame(width: 380)
            }
        }
    }

    private func schematic(_ slot: ChipSlot, _ level: ChipProgram, _ listing: [ChipLine]) -> some View {
        let directions = level.start == 0 && slot.directions.contains { $0 != .unused } ? slot.directions : nil
        let layout = layouts.layout(level, directions: directions)
        let lines = Dictionary(listing.compactMap { l in l.partID.map { ($0, l) } }) { a, _ in a }
        let moves = Binding { model.chipMoves[level] ?? [:] } set: { model.chipMoves[level] = $0.isEmpty ? nil : $0 }
        return ChipSchematic(slot: slot, layout: layout, zoom: zoom, chosen: chosen, hovered: $hovered, moves: moves) { id in
            if let id, let part = level.parts.first(where: { $0.id == id }), part.nested != nil {
                open(path + [id])
            } else {
                chosen = id == chosen ? nil : id
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let id = hovered ?? chosen, let line = lines[id] {
                Text(line.text.trimmingCharacters(in: .whitespaces))
                    .font(.caption.monospaced())
                    .foregroundStyle(ChipColours.line)
                    .lineLimit(2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    /// A line of the listing chosen: its part, in the chip it is in.
    private func choose(_ line: ChipLine, in slot: ChipSlot) {
        guard let id = line.partID, let path = slot.path(to: id) else { return }
        if path != self.path { open(path) }
        chosen = id
    }

    private func message(_ slot: ChipSlot?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "cpu").font(.largeTitle).foregroundStyle(.tertiary)
            if let slot, slot.isPrototype, let error = slot.error {
                Text("The prototype can't be burnt").font(.headline)
                Text(error.description).foregroundStyle(.secondary)
            } else if let slot, let error = slot.error {
                Text("\(slot.title) can't be read").font(.headline)
                Text(error.description).foregroundStyle(.secondary)
            } else if let slot, slot.isPrototype {
                Text("The prototype is empty").font(.headline)
                Text("A burn of it would make the empty chip: no part leads to an output pin.").foregroundStyle(.secondary)
            } else if let slot {
                Text("\(slot.title) is empty").font(.headline)
                Text("Its program is the empty chip's: no parts, no wires.").foregroundStyle(.secondary)
            } else if chip == ChipSlot.prototypeID {
                Text("No prototype here").font(.headline)
                Text("Only the Innovation Lab has one.").foregroundStyle(.secondary)
            } else {
                Text("No chips here").font(.headline)
            }
        }
    }
}

// MARK: listing

/// The chip's listing as the disassembler prints it, every byte with its
/// value lit; click a line to choose its part in the schematic.
private struct ChipListing: View {
    let slot: ChipSlot
    let lines: [ChipLine]
    let chosen: Int?
    let choose: (ChipLine) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(lines) { line in
                        row(line)
                            .padding(.horizontal, 6)
                            .background(line.partID != nil && line.partID == chosen ? Color.accentColor.opacity(0.25) : .clear)
                            .contentShape(Rectangle())
                            .onTapGesture { choose(line) }
                            .id(line.id)
                    }
                }
                .padding(.vertical, 6)
            }
            .onChange(of: chosen) {
                if let line = lines.first(where: { $0.partID == chosen && $0.role.isPart }) {
                    withAnimation { scroll.scrollTo(line.id, anchor: .center) }
                }
            }
        }
        .font(.caption.monospaced())
    }

    private func row(_ line: ChipLine) -> some View {
        let indent = Text(String(repeating: "    ", count: line.depth))
        switch line.role {
        case .header:
            return Text("\(indent)\(Text(line.operation + " {").bold())")
        case .end:
            return Text("\(indent)}")
        default:
            var text = Text("\(indent)\(Text(line.operation.padding(toLength: 7, withPad: " ", startingAt: 0)).bold())")
            for t in line.inputs { text = Text("\(text) \(token(t))") }
            if !line.outputs.isEmpty {
                text = Text("\(text)\(Text(" →").foregroundStyle(.secondary))")
                for (i, list) in line.outputs.enumerated() {
                    if i > 0 { text = Text("\(text)\(Text("  |").foregroundStyle(.tertiary))") }
                    if list.isEmpty { text = Text("\(text)\(Text(" –").foregroundStyle(.tertiary))") }
                    for t in list { text = Text("\(text) \(token(t))") }
                }
            }
            if !line.note.isEmpty { text = Text("\(text)\(Text("  " + line.note).foregroundStyle(.secondary))") }
            return text
        }
    }

    private func token(_ t: ChipLine.Token) -> Text {
        Text("\(Text(verbatim: t.name))\(Text(verbatim: "=\(t.value)").foregroundStyle(t.value != 0 ? ChipColours.on : .secondary))")
    }
}

private extension ChipLine.Role {
    var isPart: Bool {
        if case .part = self { return true }
        if case .header = self { return true }
        return false
    }
}

// MARK: schematic

/// The layouts made, kept while their chip is the same (a layout depends on
/// the program alone, not on its values).
final class ChipLayoutCache {
    private var made: [ChipLayoutKey: ChipLayout] = [:]

    func layout(_ chip: ChipProgram, directions: [ChipSlot.Direction]?) -> ChipLayout {
        let key = ChipLayoutKey(chip: chip, directions: directions)
        if let layout = made[key] { return layout }
        if made.count > 32 { made = [:] }
        let layout = ChipLayout(chip, directions: directions)
        made[key] = layout
        return layout
    }
}

private struct ChipLayoutKey: Hashable {
    let chip: ChipProgram
    let directions: [ChipSlot.Direction]?
}

/// One chip of a program laid out as a schematic (its nested chips as
/// boxes): its 8 pins where the chip has them, 1-4 down the left and 8-5
/// down the right (in by the chip table, else by how its nodes use them;
/// the unused too), and its gates, flip-flops and nested chips in columns
/// between them, each one column past the parts that feed it (the longest
/// path from the inputs, the wires that go back – feedback – left out),
/// each column ordered by where its wires come from and go to (barycentres,
/// a few sweeps).  The wires are the parts' outputs and the nodes: each from
/// an end (a box's port, a pin) to a byte it writes.  An end is kept by its
/// owner, so that a box or a pin moved takes its wires along.
struct ChipLayout {
    /// Where a wire ends: a point relative to its owner (a box's frame
    /// origin, a pin's centre: its id) and the way the wire leaves it
    /// (+1 to the right, -1 to the left).
    struct End {
        let owner: Int
        let point: CGPoint
        let facing: CGFloat
    }

    struct Port {
        let point: CGPoint
        let facing: CGFloat
        /// A nested chip's pin number.
        let label: String?
    }

    struct Box: Identifiable {
        let part: ChipProgram.Part
        var frame: CGRect
        /// Its ports, relative to the frame: inputs by the byte they read
        /// (a nested chip: its pins written here), outputs by index (a
        /// nested chip: by the pin byte read here).
        let inputs: [(byte: Int, port: Port)]
        let outputs: [(key: Int, port: Port)]
        /// A nested chip's pins neither written nor read here.
        let idle: [(byte: Int, port: Port)]
        var id: Int { part.id }

        func input(_ byte: Int) -> End? { inputs.first { $0.byte == byte }.map { end($0.port) } }
        func output(_ key: Int) -> End? { outputs.first { $0.key == key }.map { end($0.port) } }
        func end(_ port: Port) -> End { End(owner: id, point: port.point, facing: port.facing) }
        func offset(_ p: CGPoint) -> CGPoint { CGPoint(x: frame.minX + p.x, y: frame.minY + p.y) }
    }

    struct Pin: Identifiable {
        let byte: Int
        let number: Int
        /// Read by the chip (in), written by it (out), neither (nil).
        let input: Bool?
        var point: CGPoint
        var id: Int { byte }
        /// Pins 1-4 on the left, 5-8 on the right, as on the chip.
        var left: Bool { number <= 4 }
        /// A wire leaves a pin into the board.
        var end: End { End(owner: byte, point: .zero, facing: left ? 1 : -1) }
    }

    struct Wire: Identifiable {
        let id: Int
        let from: End
        let to: End
        /// The byte it writes, whose value it shows.
        let byte: Int
    }

    private(set) var size = CGSize(width: 200, height: 120)
    private(set) var boxes: [Box] = []
    private(set) var pins: [Pin] = []
    private(set) var wires: [Wire] = []
    /// Bytes written that are no port here (in the listing, not drawn).
    private(set) var loose = 0

    static let margin: CGFloat = 28
    static let pinColumn: CGFloat = 46
    static let columnGap: CGFloat = 96
    static let rowGap: CGFloat = 26

    /// Where a box (its frame's origin) or a pin (its centre) is laid out.
    func origin(of id: Int) -> CGPoint? {
        boxes.first { $0.id == id }?.frame.origin ?? pins.first { $0.id == id }?.point
    }

    init(_ chip: ChipProgram, directions: [ChipSlot.Direction]?) {
        let parts = chip.parts.filter { $0.kind != .node }
        let nodes = chip.parts.filter { $0.kind == .node }
        var written = Set<Int>(), read = Set<Int>()
        for p in chip.parts { p.outputs.forEach { written.formUnion($0) } }
        for n in nodes { read.formUnion(n.inputs) }

        // The chip's own pins, all 8: in or out by the chip table, else as its nodes use them.
        var pins = (1 ... 8).map { number -> Pin in
            let index = ChipProgram.storedIndex(ofPin: number), byte = chip.start + index
            let input: Bool?
            switch directions?[index] {
            case .input?: input = true
            case .output?: input = false
            default: input = read.contains(byte) ? true : written.contains(byte) ? false : nil
            }
            return Pin(byte: byte, number: number, input: input, point: .zero)
        }

        // The boxes and their ports.
        var boxes = parts.map { Self.box($0, written: written, read: read) }
        var inputOf: [Int: Int] = [:], outputOf: [Int: Int] = [:]      // byte → box
        for (i, b) in boxes.enumerated() {
            for p in b.inputs { inputOf[p.byte] = i }
            if b.part.kind == .chip { for p in b.outputs { outputOf[p.key] = i } }
        }

        // The graph between boxes, for the columns.
        let n = boxes.count
        var successors = Array(repeating: [Int](), count: n), fed = Set<Int>()
        let inputBytes = Set(pins.filter { $0.input == true }.map(\.byte))
        for (u, p) in parts.enumerated() {
            for list in p.outputs { for b in list { if let v = inputOf[b] { successors[u].append(v) } } }
        }
        for node in nodes {
            let s = node.inputs[0]
            for b in node.outputs.joined() {
                guard let v = inputOf[b] else { continue }
                if let u = outputOf[s] { successors[u].append(v) } else if inputBytes.contains(s) { fed.insert(v) }
            }
        }
        // Depth first from the parts the inputs feed: what reaches back is feedback.
        var state = Array(repeating: 0, count: n), finished: [Int] = [], back = Set<Int>()
        func visit(_ u: Int) {
            state[u] = 1
            for v in successors[u] {
                if state[v] == 0 { visit(v) } else if state[v] == 1 { back.insert(u * n + v) }
            }
            state[u] = 2
            finished.append(u)
        }
        for u in (0 ..< n).filter({ fed.contains($0) }) + (0 ..< n).filter({ !fed.contains($0) }) where state[u] == 0 {
            visit(u)
        }
        var layer = Array(repeating: 0, count: n)
        for u in finished.reversed() {
            for v in successors[u] where !back.contains(u * n + v) { layer[v] = max(layer[v], layer[u] + 1) }
        }
        // A part nothing feeds goes next to the first it feeds.
        var predecessors = Array(repeating: [Int](), count: n)
        for u in 0 ..< n { for v in successors[u] where !back.contains(u * n + v) { predecessors[v].append(u) } }
        for u in finished where predecessors[u].isEmpty && !fed.contains(u) {
            let next = successors[u].filter { !back.contains(u * n + $0) }.map { layer[$0] }
            if let first = next.min(), first > 0 { layer[u] = first - 1 }
        }

        // Columns, ordered by barycentre; the pins in 4 rows a side.
        let columns = (layer.max() ?? -1) + 1
        var column = (0 ..< columns).map { c in (0 ..< n).filter { layer[$0] == c } }
        var x = Self.margin + Self.pinColumn
        var columnX: [CGFloat] = []
        for c in 0 ..< columns {
            columnX.append(x)
            let width = column[c].map { boxes[$0].frame.width }.max() ?? 0
            x += width + Self.columnGap
        }
        let right = columns == 0 ? x + 80 : x - Self.columnGap + 70
        let tallest = column.map { c in c.reduce(0) { $0 + boxes[$1].frame.height + Self.rowGap } }.max() ?? 0
        let height = max(tallest, 4 * 44)
        for k in pins.indices {
            let row = CGFloat(pins[k].left ? pins[k].number - 1 : 8 - pins[k].number)
            pins[k].point = CGPoint(x: pins[k].left ? Self.margin + 10 : right, y: Self.margin + (row + 0.5) * height / 4)
        }
        for c in 0 ..< columns {
            var y = Self.margin + (height - column[c].reduce(0) { $0 + boxes[$1].frame.height + Self.rowGap } + Self.rowGap) / 2
            for i in column[c] {
                boxes[i].frame.origin = CGPoint(x: columnX[c], y: y)
                y += boxes[i].frame.height + Self.rowGap
            }
        }
        let pinY = Dictionary(uniqueKeysWithValues: pins.map { ($0.byte, $0.point.y) })
        // Where each box's wires come from and go to (box centres, pins).
        var incoming = Array(repeating: [(box: Int?, byte: Int)](), count: n)
        var outgoing = Array(repeating: [(box: Int?, byte: Int)](), count: n)
        for (u, p) in parts.enumerated() {
            for b in p.outputs.joined() {
                if let v = inputOf[b] {
                    if !back.contains(u * n + v) { incoming[v].append((u, b)); outgoing[u].append((v, b)) }
                } else if pinY[b] != nil { outgoing[u].append((nil, b)) }
            }
        }
        for node in nodes {
            let s = node.inputs[0]
            for b in node.outputs.joined() {
                let u = outputOf[s], v = inputOf[b]
                if let v, let u, !back.contains(u * n + v) { incoming[v].append((u, b)); outgoing[u].append((v, b)) }
                if let v, u == nil, pinY[s] != nil { incoming[v].append((nil, s)) }
                if let u, v == nil, pinY[b] != nil { outgoing[u].append((nil, b)) }
            }
        }
        func centre(_ end: (box: Int?, byte: Int)) -> CGFloat? {
            if let b = end.box { return boxes[b].frame.midY }
            return pinY[end.byte]
        }
        for sweep in 0 ..< 6 {
            let forward = sweep % 2 == 0
            for c in forward ? Array(0 ..< columns) : Array((0 ..< columns).reversed()) {
                let wanted = column[c].map { i -> CGFloat in
                    let ys = (forward ? incoming[i] : outgoing[i]).compactMap(centre)
                    return ys.isEmpty ? boxes[i].frame.midY : ys.reduce(0, +) / CGFloat(ys.count)
                }
                let order = column[c].indices.sorted { wanted[$0] < wanted[$1] || (wanted[$0] == wanted[$1] && $0 < $1) }
                column[c] = order.map { column[c][$0] }
                let want = order.map { wanted[$0] }
                // Each as near as it wants, below the one before it, then the column moved to fit best.
                var bottom = -CGFloat.infinity, shift: CGFloat = 0
                for (k, i) in column[c].enumerated() {
                    let h = boxes[i].frame.height
                    let y = max(want[k] - h / 2, bottom + Self.rowGap)
                    boxes[i].frame.origin.y = y
                    bottom = y + h
                    shift += want[k] - (y + h / 2)
                }
                if !column[c].isEmpty {
                    shift /= CGFloat(column[c].count)
                    for i in column[c] { boxes[i].frame.origin.y += shift }
                }
            }
        }
        // All of it below the margin.
        let top = (boxes.map(\.frame.minY) + pins.map(\.point.y)).min() ?? Self.margin
        let dy = Self.margin + 8 - top
        for i in boxes.indices { boxes[i].frame.origin.y += dy }
        for k in pins.indices { pins[k].point.y += dy }

        // The wires.
        var wires: [Wire] = [], loose = 0
        let pinEnd = Dictionary(uniqueKeysWithValues: pins.map { ($0.byte, $0.end) })
        func target(_ b: Int) -> End? {
            if let i = inputOf[b], let e = boxes[i].input(b) { return e }
            if let e = pinEnd[b] { return e }
            if let i = outputOf[b], let e = boxes[i].output(b) { return e }
            return nil
        }
        func add(_ from: End, _ b: Int) {
            guard let to = target(b) else {
                loose += 1
                return
            }
            wires.append(Wire(id: wires.count, from: from, to: to, byte: b))
        }
        for (u, p) in parts.enumerated() {
            for (k, list) in p.outputs.enumerated() {
                guard let from = boxes[u].output(k) else { continue }
                for b in list { add(from, b) }
            }
        }
        for node in nodes {
            let s = node.inputs[0]
            guard let from = outputOf[s].flatMap({ boxes[$0].output(s) }) ?? target(s) else {
                loose += node.outputs[0].count
                continue
            }
            for b in node.outputs[0] { add(from, b) }
        }

        let maxX = max(right, boxes.map(\.frame.maxX).max() ?? 0) + Self.margin + 14
        let maxY = ((boxes.map(\.frame.maxY) + pins.map(\.point.y)).max() ?? 100) + Self.margin + 24
        self.size = CGSize(width: maxX, height: maxY)
        self.boxes = boxes
        self.pins = pins
        self.wires = wires
        self.loose = loose
    }

    /// A part's box and ports (its frame at the origin).  A nested chip has
    /// its 8 pins as the chip has them: 1-4 down the left, 8-5 down the right.
    private static func box(_ p: ChipProgram.Part, written: Set<Int>, read: Set<Int>) -> Box {
        func port(_ x: CGFloat, _ y: CGFloat, _ facing: CGFloat, _ label: String? = nil) -> Port {
            Port(point: CGPoint(x: x, y: y), facing: facing, label: label)
        }
        switch p.kind {
        case .not:
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: 44, height: 28),
                       inputs: [(p.inputs[0], port(0, 14, -1))], outputs: [(0, port(44, 14, 1))], idle: [])
        case .flipFlop:
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: 52, height: 52),
                       inputs: [(p.inputs[0], port(0, 14, -1)), (p.inputs[1], port(0, 38, -1))],
                       outputs: [(0, port(52, 14, 1)), (1, port(52, 38, 1))], idle: [])
        case .chip:
            let chip = p.nested!
            let width: CGFloat = 76, height: CGFloat = 4 * 18 + 26
            var ins: [(byte: Int, port: Port)] = [], outs: [(key: Int, port: Port)] = [], idle: [(byte: Int, port: Port)] = []
            for number in 1 ... 8 {
                let byte = chip.start + ChipProgram.storedIndex(ofPin: number)
                let left = number <= 4, row = CGFloat(left ? number - 1 : 8 - number)
                let pin = port(left ? 0 : width, 22 + (row + 0.5) * (height - 26) / 4, left ? -1 : 1, "\(number)")
                if written.contains(byte) {
                    ins.append((byte, pin))
                } else if read.contains(byte) {
                    outs.append((byte, pin))
                } else {
                    idle.append((byte, pin))
                }
            }
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: width, height: height), inputs: ins, outputs: outs, idle: idle)
        default:
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: 46, height: 36),
                       inputs: [(p.inputs[0], port(0, 11, -1)), (p.inputs[1], port(0, 25, -1))],
                       outputs: [(0, port(46, 18, 1))], idle: [])
        }
    }
}

/// A chip's schematic (`ChipLayout`) drawn with the values of its bytes now:
/// the wires lit by the byte they write, each gate's output by its inputs,
/// a flip-flop's half that is on, the pins.  The part or pin under the
/// pointer and the one chosen show their wires; a click chooses one, opens
/// a nested chip; a drag moves one (`moves`, by id, from where the layout
/// has it).  Fits the space it has (between half and one and a half times),
/// then by `zoom`; scrolls if larger.
private struct ChipSchematic: View {
    let slot: ChipSlot
    let layout: ChipLayout
    let zoom: Double
    let chosen: Int?
    @Binding var hovered: Int?
    @Binding var moves: [Int: CGSize]
    let click: (Int?) -> Void
    /// The box or pin being dragged, and its move when the drag began.
    @State private var drag: (id: Int, from: CGSize)?

    /// The layout with the moves: the boxes and pins where they are now.
    private struct Placed {
        var boxes: [ChipLayout.Box] = []
        var pins: [ChipLayout.Pin] = []
        /// Each box's frame origin, each pin's centre, by id.
        var origins: [Int: CGPoint] = [:]
        var size = CGSize.zero

        func point(_ end: ChipLayout.End) -> CGPoint {
            let o = origins[end.owner] ?? .zero
            return CGPoint(x: o.x + end.point.x, y: o.y + end.point.y)
        }

        /// Spread over a view of `view` (in the layout's units) where it is
        /// smaller: the pins 5-8 at its right edge, the boxes centred
        /// between, all centred in its height.  Where larger it is as it is
        /// (and scrolls, growing to the right and down).
        func filling(_ view: CGSize) -> Placed {
            let dx = max(view.width - size.width, 0), dy = max(view.height - size.height, 0) / 2
            guard dx > 0 || dy > 0 else { return self }
            var out = self
            out.boxes = boxes.map { b in var b = b; b.frame = b.frame.offsetBy(dx: dx / 2, dy: dy); return b }
            out.pins = pins.map { p in
                var p = p
                p.point = CGPoint(x: p.point.x + (p.left ? 0 : dx), y: p.point.y + dy)
                return p
            }
            out.origins = [:]
            for b in out.boxes { out.origins[b.id] = b.frame.origin }
            for p in out.pins { out.origins[p.id] = p.point }
            out.size = CGSize(width: size.width + dx, height: size.height + 2 * dy)
            return out
        }
    }

    private func placed() -> Placed {
        var placed = Placed()
        placed.boxes = layout.boxes.map { b in
            var b = b
            if let m = moves[b.id] { b.frame = b.frame.offsetBy(dx: m.width, dy: m.height) }
            return b
        }
        placed.pins = layout.pins.map { p in
            var p = p
            if let m = moves[p.id] { p.point = CGPoint(x: p.point.x + m.width, y: p.point.y + m.height) }
            return p
        }
        for b in placed.boxes { placed.origins[b.id] = b.frame.origin }
        for p in placed.pins { placed.origins[p.id] = p.point }
        let m = ChipLayout.margin
        placed.size = CGSize(
            width: max(layout.size.width, (placed.boxes.map(\.frame.maxX) + placed.pins.map(\.point.x)).max().map { $0 + m + 14 } ?? 0),
            height: max(layout.size.height, (placed.boxes.map(\.frame.maxY) + placed.pins.map(\.point.y)).max().map { $0 + m + 24 } ?? 0))
        return placed
    }

    var body: some View {
        GeometryReader { geo in
            let fit = min(geo.size.width / layout.size.width, geo.size.height / layout.size.height)
            let scale = min(max(fit, 0.5), 1.5) * zoom
            // A point short of the view, so that rounding brings no scroller.
            let placed = placed().filling(CGSize(width: max(geo.size.width - 1, 0) / scale,
                                                 height: max(geo.size.height - 1, 0) / scale))
            ScrollView([.horizontal, .vertical]) {
                Canvas { ctx, _ in
                    ctx.scaleBy(x: scale, y: scale)
                    draw(placed, &ctx)
                }
                .frame(width: placed.size.width * scale, height: placed.size.height * scale)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard drag == nil else { return }
                    switch phase {
                    case .active(let p): hovered = item(at: p, scale: scale, placed)
                    case .ended: hovered = nil
                    }
                }
                .onTapGesture { p in click(item(at: p, scale: scale, placed)) }
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { g in move(g, scale: scale, placed) }
                        .onEnded { _ in drag = nil }
                )
                .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .topLeading)
            }
        }
        .background(ChipColours.board)
    }

    /// The pin or box at `p` (in the view's points).
    private func item(at p: CGPoint, scale: CGFloat, _ placed: Placed) -> Int? {
        let q = CGPoint(x: p.x / scale, y: p.y / scale)
        if let pin = placed.pins.first(where: { hypot($0.point.x - q.x, $0.point.y - q.y) <= 12 }) { return pin.id }
        return placed.boxes.first { $0.frame.insetBy(dx: -4, dy: -4).contains(q) }?.id
    }

    /// Moves the box or pin the drag began on, no further up or left than the board's edge.
    private func move(_ g: DragGesture.Value, scale: CGFloat, _ placed: Placed) {
        if drag == nil {
            guard let id = item(at: g.startLocation, scale: scale, placed) else { return }
            drag = (id, moves[id] ?? .zero)
            hovered = id
        }
        guard let drag, let base = layout.origin(of: drag.id) else { return }
        let low: CGFloat = layout.pins.contains { $0.id == drag.id } ? 12 : 4
        moves[drag.id] = CGSize(width: max(drag.from.width + g.translation.width / scale, low - base.x),
                                height: max(drag.from.height + g.translation.height / scale, low - base.y))
    }

    private func draw(_ placed: Placed, _ ctx: inout GraphicsContext) {
        let focus = hovered ?? chosen
        let lit = { (w: ChipLayout.Wire) in focus != nil && (w.from.owner == focus || w.to.owner == focus) }
        // Off wires under on ones, the focused part's on top.
        for w in layout.wires.sorted(by: { order($0, lit($0)) < order($1, lit($1)) }) {
            let on = slot.value(w.byte) != 0
            let colour = lit(w) ? (on ? ChipColours.on : Color.accentColor) : ChipColours.of(slot.value(w.byte))
            let to = placed.point(w.to)
            ctx.stroke(path(from: placed.point(w.from), w.from.facing, to: to, w.to.facing),
                       with: .color(colour.opacity(focus == nil || lit(w) ? 1 : 0.55)),
                       style: StrokeStyle(lineWidth: lit(w) ? 2.4 : on ? 1.8 : 1.2, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: to.x - 2, y: to.y - 2, width: 4, height: 4)), with: .color(colour))
        }
        for b in placed.boxes { draw(b, &ctx, focused: b.id == focus, chosen: b.id == chosen) }
        for pin in placed.pins { draw(pin, &ctx, focused: pin.id == focus, chosen: pin.id == chosen) }
        if layout.loose > 0 {
            ctx.draw(Text("\(layout.loose) wires to bytes not drawn (see the listing)").font(.caption2).foregroundStyle(ChipColours.label),
                     at: CGPoint(x: 8, y: 6), anchor: .topLeading)
        }
    }

    private func order(_ w: ChipLayout.Wire, _ lit: Bool) -> Int { lit ? 2 : slot.value(w.byte) }

    /// A wire leaving `from` the way it faces and coming into `to` from the
    /// way that faces; round below both if each is behind the other.
    private func path(from: CGPoint, _ out: CGFloat, to: CGPoint, _ into: CGFloat) -> Path {
        var p = Path()
        p.move(to: from)
        if out == -into && out * (to.x - from.x) <= 4 {
            let low = max(from.y, to.y) + 30
            p.addCurve(to: CGPoint(x: from.x + out * 18, y: low), control1: CGPoint(x: from.x + out * 30, y: from.y),
                       control2: CGPoint(x: from.x + out * 30, y: low))
            p.addLine(to: CGPoint(x: to.x + into * 18, y: low))
            p.addCurve(to: to, control1: CGPoint(x: to.x + into * 30, y: low), control2: CGPoint(x: to.x + into * 30, y: to.y))
        } else {
            let d = max(24, abs(to.x - from.x) / 2)
            p.addCurve(to: to, control1: CGPoint(x: from.x + out * d, y: from.y), control2: CGPoint(x: to.x + into * d, y: to.y))
        }
        return p
    }

    private func draw(_ b: ChipLayout.Box, _ ctx: inout GraphicsContext, focused: Bool, chosen: Bool) {
        let r = b.frame, part = b.part
        let outline = chosen ? Color.accentColor : focused ? Color.white : ChipColours.line
        let width: CGFloat = chosen || focused ? 2 : 1.2
        func v(_ k: Int) -> Int { slot.value(part.inputs[k]) }
        switch part.kind {
        case .chip:
            let body = Path(roundedRect: r, cornerRadius: 4)
            ctx.fill(body, with: .color(ChipColours.body))
            ctx.stroke(body, with: .color(outline), lineWidth: width)
            var notch = Path()
            notch.addArc(center: CGPoint(x: r.midX, y: r.minY), radius: 6, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            ctx.stroke(notch, with: .color(outline), lineWidth: 1)
            ctx.draw(Text(part.name).font(.caption.bold()).foregroundStyle(ChipColours.line), at: CGPoint(x: r.midX, y: r.minY + 12))
            let used = b.inputs.map { ($0.byte, $0.port, true) } + b.outputs.map { ($0.key, $0.port, true) }
            for (byte, port, wired) in used + b.idle.map({ ($0.byte, $0.port, false) }) {
                let p = b.offset(port.point)
                let colour = wired ? ChipColours.of(slot.value(byte)) : Color(white: 0.4).opacity(0.5)
                ctx.fill(Path(CGRect(x: port.facing < 0 ? p.x - 1 : p.x - 5, y: p.y - 3, width: 6, height: 6)), with: .color(colour))
                if let label = port.label {
                    ctx.draw(Text(label).font(.system(size: 9).monospaced()).foregroundStyle(ChipColours.label.opacity(wired ? 1 : 0.5)),
                             at: CGPoint(x: p.x - port.facing * 11, y: p.y))
                }
            }
        case .flipFlop:
            let body = Path(roundedRect: r, cornerRadius: 3)
            ctx.fill(body, with: .color(ChipColours.body))
            for (k, s) in part.state.enumerated() where slot.value(s) != 0 {
                let half = CGRect(x: r.minX, y: r.minY + CGFloat(k) * r.height / 2, width: r.width, height: r.height / 2)
                ctx.fill(Path(roundedRect: half.insetBy(dx: 2, dy: 2), cornerRadius: 2), with: .color(ChipColours.on.opacity(0.45)))
            }
            ctx.stroke(body, with: .color(outline), lineWidth: width)
            var middle = Path()
            middle.move(to: CGPoint(x: r.minX, y: r.midY))
            middle.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            ctx.stroke(middle, with: .color(outline.opacity(0.6)), lineWidth: 0.8)
            ctx.draw(Text("FF").font(.caption2.bold()).foregroundStyle(ChipColours.line), at: CGPoint(x: r.midX, y: r.midY))
            for (k, output) in b.outputs.enumerated() {
                stub(b.offset(output.port.point), value: slot.value(part.state[k]), &ctx)
            }
        default:
            let out: Int
            switch part.kind {
            case .and: out = v(0) & v(1)
            case .or: out = v(0) | v(1)
            case .xor: out = v(0) ^ v(1)
            default: out = 1 - v(0)
            }
            let shape = gate(part.kind, in: r)
            ctx.fill(shape, with: .color(out != 0 ? ChipColours.on.opacity(0.3) : ChipColours.body))
            ctx.stroke(shape, with: .color(outline), lineWidth: width)
            if part.kind == .xor {
                var extra = Path()
                extra.move(to: CGPoint(x: r.minX - 5, y: r.minY))
                extra.addQuadCurve(to: CGPoint(x: r.minX - 5, y: r.maxY), control: CGPoint(x: r.minX + 6, y: r.midY))
                ctx.stroke(extra, with: .color(outline), lineWidth: width)
            }
            if let output = b.outputs.first { stub(b.offset(output.port.point), value: out, &ctx) }
        }
        for (k, input) in b.inputs.enumerated() where part.kind != .chip {
            let p = b.offset(input.port.point)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(ChipColours.of(v(k))))
        }
        ctx.draw(Text(part.name).font(.system(size: 9)).foregroundStyle(ChipColours.label), at: CGPoint(x: r.midX, y: r.maxY + 3), anchor: .top)
    }

    /// A dot at an output in its value's colour.
    private func stub(_ p: CGPoint, value: Int, _ ctx: inout GraphicsContext) {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(ChipColours.of(value)))
    }

    /// A gate's symbol in `r` (AND: a D; OR, XOR: a shield; NOT: a triangle with a bubble).
    private func gate(_ kind: ChipProgram.Kind, in r: CGRect) -> Path {
        var p = Path()
        switch kind {
        case .and:
            let radius = r.height / 2
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
            p.addArc(center: CGPoint(x: r.maxX - radius, y: r.midY), radius: radius,
                     startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        case .or, .xor:
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.minX + r.width * 0.75, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY), control: CGPoint(x: r.minX + r.width * 0.75, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.minX + 11, y: r.midY))
        default:
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - 9, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
            p.addEllipse(in: CGRect(x: r.maxX - 9, y: r.midY - 4.5, width: 9, height: 9))
        }
        return p
    }

    /// A pin: its number in a circle in its value's colour (faint if
    /// unused), in or out below.
    private func draw(_ pin: ChipLayout.Pin, _ ctx: inout GraphicsContext, focused: Bool, chosen: Bool) {
        let p = pin.point, value = slot.value(pin.byte), used = pin.input != nil
        let circle = Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
        let outline = chosen ? Color.accentColor : focused ? Color.white : ChipColours.line
        ctx.opacity = used ? 1 : 0.4
        ctx.fill(circle, with: .color(value != 0 ? ChipColours.on : ChipColours.body))
        ctx.stroke(circle, with: .color(outline), lineWidth: chosen || focused ? 2 : 1.2)
        ctx.draw(Text("\(pin.number)").font(.caption2.bold().monospaced()).foregroundStyle(value != 0 ? .black : ChipColours.line), at: p)
        ctx.draw(Text(pin.input.map { $0 ? "in" : "out" } ?? "unused").font(.system(size: 9)).foregroundStyle(ChipColours.label),
                 at: CGPoint(x: p.x, y: p.y + 12), anchor: .top)
        ctx.opacity = 1
    }
}
