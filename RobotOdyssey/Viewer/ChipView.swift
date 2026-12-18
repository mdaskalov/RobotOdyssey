import AppKit
import SwiftUI

/// What the chip view shows: the schematic, the listing or both.
enum ChipViewMode: String, CaseIterable, Identifiable {
    case schematic = "Schematic", listing = "Listing", both = "Both"
    var id: String { rawValue }
}

/// A part's name as the chip views show it ("AND3", "FF1.out1",
/// "Chip2.pin4"): every part's type bold, its number a subscript, so the
/// type stands out.
enum ChipNameText {
    /// The caption size: the listing's and the chips' names in the schematic.
    static let captionSize = NSFont.preferredFont(forTextStyle: .caption1).pointSize

    /// `name` at `size`; `bold`: the rest of it bold too (a key).
    static func text(_ name: String, size: CGFloat, design: Font.Design = .default, bold: Bool = false) -> Text {
        let font = Font.system(size: size, design: design)
        let small = Font.system(size: (size * 0.75).rounded(), design: design)
        func plain(_ s: Substring) -> Text {
            let t = Text(verbatim: String(s)).font(font)
            return bold ? t.bold() : t
        }
        var out = Text(verbatim: ""), rest = name[...]
        while let m = rest.firstMatch(of: /(XOR|AND|OR|NOT|FF|Chip|Node)(\d+)/) {
            let type = Text(verbatim: String(m.1)).font(font).bold()
            let number = Text(verbatim: String(m.2)).font(small).baselineOffset(-(size * 0.25).rounded())
            out = Text("\(out)\(plain(rest[..<m.range.lowerBound]))\(type)\(number)")
            rest = rest[m.range.upperBound...]
        }
        return Text("\(out)\(plain(rest))")
    }

    /// `name` as `text` makes it, monospaced, for an AppKit text.
    static func attributed(_ name: String, size: CGFloat, bold: Bool = false, colour: NSColor) -> NSAttributedString {
        let regular = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        let heavy = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        let small = NSFont.monospacedSystemFont(ofSize: (size * 0.75).rounded(), weight: .regular)
        let out = NSMutableAttributedString()
        func add(_ s: Substring, _ font: NSFont, offset: CGFloat = 0) {
            out.append(NSAttributedString(string: String(s), attributes: [.font: font, .foregroundColor: colour, .baselineOffset: offset]))
        }
        var rest = name[...]
        while let m = rest.firstMatch(of: /(XOR|AND|OR|NOT|FF|Chip|Node)(\d+)/) {
            add(rest[..<m.range.lowerBound], regular)
            add(m.1, heavy)
            add(m.2, small, offset: -(size * 0.25).rounded())
            rest = rest[m.range.upperBound...]
        }
        add(rest, regular)
        return out
    }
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
/// (`ChipLayout`), its description (`ChipSlot.listing`), or both, the
/// values as the game has them now.  A nested chip opens with a click; the
/// path to it is above (with a back button), with the chip's address and
/// pins.  Parts can be dragged (`ViewerModel.chipMoves`), pins stay; a click
/// on an input pin with no wire switches it in the running game
/// (`ViewerModel.setChipPin`).
struct ChipView: View {
    var model: ViewerModel
    let world: World
    let chip: Int
    /// The nested chips opened (their parts' ids), outermost first.
    @State private var path: [Int] = []
    /// The part chosen (in the schematic or the listing) and the part or pin under the pointer.
    @State private var chosen: Int?
    @State private var hovered: Int?
    @State private var layouts = ChipLayoutCache()
    @State private var zoom = 1.0
    /// The listing's widest line (with its padding), as measured.
    @State private var listingWidth: CGFloat?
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
                    .help("Put the parts you moved back where the layout has them")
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
            // Esc also while the listing has the keys (the room's canvas closes it itself).
            Button("Back to the Room", systemImage: "xmark") { model.selectedChip = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help("Show the room again (Esc)")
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
            ChipListing(lines: lines, chosen: chosen, width: $listingWidth) { choose($0, in: slot) }
        case .both:
            // The divider moves: the listing from a narrow column up to its
            // widest line (unknown until measured: no limit).
            HSplitView {
                schematic(slot, level, lines)
                    .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                ChipListing(lines: lines, chosen: chosen, width: $listingWidth) { choose($0, in: slot) }
                    .frame(minWidth: Self.listingMinWidth, idealWidth: 420,
                           maxWidth: listingWidth.map { max(Self.listingMinWidth, $0) } ?? .infinity,
                           maxHeight: .infinity)
            }
        }
    }

    private static let listingMinWidth: CGFloat = 220

    private func schematic(_ slot: ChipSlot, _ level: ChipProgram, _ listing: [ChipLine]) -> some View {
        let directions = level.start == 0 && slot.directions.contains { $0 != .unused } ? slot.directions : nil
        let layout = layouts.layout(level, directions: directions)
        let notes = listing.notes
        let settable = settablePins(slot, level, layout)
        let moves = Binding { model.chipMoves[level] ?? [:] } set: { model.chipMoves[level] = $0.isEmpty ? nil : $0 }
        return ChipSchematic(slot: slot, layout: layout, zoom: zoom, chosen: chosen, settable: settable,
                             hovered: $hovered, moves: moves) { id in
            if let id, layout.pins.contains(where: { $0.id == id }) {
                // A pin: one that can be set switches, the others take no click.
                if settable.contains(id) { model.setChipPin(slot.id, index: id, on: slot.value(id) == 0, in: world) }
            } else if let id, let part = level.parts.first(where: { $0.id == id }), part.nested != nil {
                open(path + [id])
            } else {
                chosen = id == chosen ? nil : id
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let id = hovered ?? chosen, let lines = notes[id] {
                let hint = settable.contains(id)
                    ? Text(verbatim: "   click: \(slot.value(id) == 0 ? "on" : "off")").foregroundStyle(.secondary) : Text(verbatim: "")
                Text("\(ChipListing.styled(lines))\(hint)")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                    .environment(\.colorScheme, .dark)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    /// The pins a click sets: the chip's own inputs (not a nested chip's,
    /// not the prototype's) with no wire on the chip in the room – the game
    /// leaves those as they are (CHIP_PINS_UPDATE) – while the game runs.
    private func settablePins(_ slot: ChipSlot, _ level: ChipProgram, _ layout: ChipLayout) -> Set<Int> {
        guard level.start == 0, !slot.isPrototype, model.runsChips(world) else { return [] }
        return Set(layout.pins.filter { $0.input == true && !slot.wired[$0.byte] }.map(\.byte))
    }

    /// A line of the listing chosen: its part, in the chip it is in.
    private func choose(_ line: ChipLine, in slot: ChipSlot) {
        guard let id = line.item, let path = slot.path(to: id) else { return }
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

/// The chip's description (`ChipSlot.listing`), every name lit by its
/// value, as one text: a drag selects (to copy), a click chooses the
/// line's part in the schematic (`choose`); the chosen part's lines are
/// marked and scrolled to.
private struct ChipListing: NSViewRepresentable {
    let lines: [ChipLine]
    let chosen: Int?
    /// Set to the widest line's width (with the padding and a legacy scroller).
    @Binding var width: CGFloat?
    let choose: (ChipLine) -> Void

    static let inset = NSSize(width: 6, height: 6)

    final class Coordinator {
        var lines: [ChipLine] = []
        /// Each line's characters, its newline included.
        var ranges: [NSRange] = []
        var chosen: Int?
        var choose: (ChipLine) -> Void = { _ in }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let text = ListingTextView(usingTextLayoutManager: false)
        text.coordinator = context.coordinator
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = true
        text.drawsBackground = false
        text.textContainerInset = Self.inset
        text.textContainer?.lineFragmentPadding = 0
        // No wrapping: as wide as the widest line, at least as the view.
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.selectedTextAttributes = [.backgroundColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.3) : NSColor.black.withAlphaComponent(0.15)
        }]
        scroll.documentView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? ListingTextView, let storage = text.textStorage else { return }
        let c = context.coordinator
        c.choose = choose
        let (string, ranges) = Self.attributed(lines)
        if !storage.isEqual(to: string) {
            // Each tick: the same text but its values, the selection kept.
            let selection = text.selectedRanges
            storage.setAttributedString(string)
            let length = storage.length
            text.selectedRanges = selection.map {
                let r = $0.rangeValue
                return NSValue(range: NSRange(location: min(r.location, length), length: min(r.length, length - min(r.location, length))))
            }
            c.lines = lines
            c.ranges = ranges
            if let manager = text.layoutManager, let container = text.textContainer {
                manager.ensureLayout(for: container)
                let used = manager.usedRect(for: container).width + 2 * Self.inset.width
                let scroller = NSScroller.preferredScrollerStyle == .legacy
                    ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
                let new = (used + scroller).rounded(.up)
                if new != width { DispatchQueue.main.async { width = new } }
            }
            text.needsDisplay = true
        }
        if c.chosen != chosen {
            c.chosen = chosen
            text.needsDisplay = true
            if let i = lines.firstIndex(where: { $0.item == chosen && $0.opens }), i < c.ranges.count {
                text.scrollRangeToVisible(c.ranges[i])
            }
        }
    }

    /// The lines as one text, each line's characters.
    static func attributed(_ lines: [ChipLine]) -> (NSAttributedString, [NSRange]) {
        let out = NSMutableAttributedString(), size = ChipNameText.captionSize
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular),
                                                    .foregroundColor: NSColor.labelColor]
        var ranges: [NSRange] = []
        for (i, line) in lines.enumerated() {
            let start = out.length
            out.append(NSAttributedString(string: String(repeating: "  ", count: line.depth), attributes: plain))
            for piece in line.pieces {
                switch piece {
                case .key(let s, let v):
                    out.append(ChipNameText.attributed(s, size: size, bold: true, colour: v ?? 0 != 0 ? NSColor(ChipColours.on) : .labelColor))
                case .name(let s, let v):
                    out.append(ChipNameText.attributed(s, size: size, colour: v != 0 ? NSColor(ChipColours.on) : .labelColor))
                case .field(let s), .mark(let s):
                    out.append(NSAttributedString(string: s, attributes: plain))
                }
            }
            if i < lines.count - 1 { out.append(NSAttributedString(string: "\n", attributes: plain)) }
            ranges.append(NSRange(location: start, length: out.length - start))
        }
        return (out, ranges)
    }

    /// A line's pieces for the schematic's note: keys bold, keys and names
    /// orange when on, the rest primary; parts' types bold, their numbers
    /// subscripts.
    static func styled(_ pieces: [ChipLine.Piece]) -> Text {
        let size = ChipNameText.captionSize
        return pieces.reduce(Text(verbatim: "")) { text, piece in
            let next: Text = switch piece {
            case .key(let s, let v):
                ChipNameText.text(s, size: size, design: .monospaced, bold: true)
                    .foregroundStyle(v ?? 0 != 0 ? ChipColours.on : Color.primary)
            case .field(let s), .mark(let s): Text(verbatim: s).foregroundStyle(Color.primary)
            case .name(let s, let v):
                ChipNameText.text(s, size: size, design: .monospaced).foregroundStyle(v != 0 ? ChipColours.on : Color.primary)
            }
            return Text("\(text)\(next)")
        }
    }

    /// Lines as one text, indented from the first's depth.
    static func styled(_ lines: [ChipLine]) -> Text {
        let base = lines.map(\.depth).min() ?? 0
        return lines.enumerated().reduce(Text(verbatim: "")) { text, l in
            let indent = Text(verbatim: (l.offset > 0 ? "\n" : "") + String(repeating: "  ", count: l.element.depth - base))
            return Text("\(text)\(indent)\(styled(l.element.pieces))")
        }
    }
}

/// The listing's text: a click (no selection made) chooses its line; the
/// chosen part's lines marked across the whole width.
private final class ListingTextView: NSTextView {
    weak var coordinator: ChipListing.Coordinator?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event) // tracks the drag, if any, to the mouse up
        guard event.clickCount == 1, selectedRange().length == 0, let c = coordinator else { return }
        let index = characterIndexForInsertion(at: point)
        if let i = c.ranges.firstIndex(where: { index >= $0.location && index < NSMaxRange($0) }) ?? (c.ranges.isEmpty ? nil : c.ranges.count - 1),
           i < c.lines.count {
            c.choose(c.lines[i])
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let c = coordinator, let chosen = c.chosen, let manager = layoutManager, let container = textContainer {
            NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
            for (i, line) in c.lines.enumerated() where line.item == chosen && i < c.ranges.count {
                let glyphs = manager.glyphRange(forCharacterRange: c.ranges[i], actualCharacterRange: nil)
                var rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
                rect.origin.y += textContainerOrigin.y
                rect.origin.x = bounds.minX
                rect.size.width = bounds.width
                rect.fill()
            }
        }
        super.draw(dirtyRect)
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

/// How a part lies on the board: as laid out (its outputs to the right) or
/// turned by quarters clockwise (outputs down, left, up), and maybe
/// mirrored across the way its outputs face first (a gate's two inputs,
/// a flip-flop's halves, the other way round).  A pin's turn is the way its
/// wires leave it.
struct ChipTurn: Hashable {
    /// Quarter turns clockwise: 0 as laid out, 1 down, 2 left, 3 up.
    var quarter = 0
    var flipped = false

    /// The size of a part `size` large, turned.
    func size(_ size: CGSize) -> CGSize {
        quarter % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    /// From the part's own frame (as laid out, at the origin, `size`) to
    /// its turned frame at the origin.
    func transform(_ size: CGSize) -> CGAffineTransform {
        var t = flipped ? CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height) : .identity
        var s = size
        for _ in 0 ..< quarter {
            // (x, y) → (h - y, x): a quarter turn clockwise of a frame h high.
            t = t.concatenating(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: s.height, ty: 0))
            s = CGSize(width: s.height, height: s.width)
        }
        return t
    }

    /// A way `v` of the part's own frame, turned.
    func apply(_ v: CGVector) -> CGVector {
        let t = transform(.zero)
        return CGVector(dx: t.a * v.dx + t.c * v.dy, dy: t.b * v.dx + t.d * v.dy)
    }

    /// The way right, turned: a pin's wires'.
    var direction: CGVector { apply(CGVector(dx: 1, dy: 0)) }
}

/// One chip of a program laid out as a schematic (its nested chips as
/// boxes): its 8 pins where the chip has them, 1-4 down the left and 8-5
/// down the right (in by the chip table, else by how its nodes use them;
/// the unused too), and its gates, flip-flops and nested chips on a grid
/// between them, placed and turned as a reverse burn places them in the
/// prototype (`CircuitPlacer`): near what they are wired to, with the
/// room's choices (a gate up or down, a flip-flop outputs up, a nested
/// chip as it is).  The wires are the parts' outputs and the nodes: each
/// from an end (a box's port, a pin) to a byte it writes.  An end is kept
/// by its owner, so that a box moved takes its wires along; and the way a
/// part lies follows where its wires go (`turns`).
struct ChipLayout {
    /// Where a wire ends: a point in its owner's own frame (a box as laid
    /// out, unturned; a pin: its centre, zero) and the way the wire leaves
    /// it there.
    struct End {
        let owner: Int
        let point: CGPoint
        let facing: CGVector
    }

    struct Port {
        let point: CGPoint
        let facing: CGVector
        /// A nested chip's pin number.
        let label: String?
    }

    struct Box: Identifiable {
        let part: ChipProgram.Part
        /// Where it is laid out, unturned (its ports relative to its origin).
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

        /// The ways it can lie, as the prototype's parts in the room can: a
        /// gate up or down (outputs up first), its inputs either way round
        /// (not a NOT's); a flip-flop outputs up; a nested chip as laid out.
        var turns: [ChipTurn] {
            switch part.kind {
            case .chip: [ChipTurn()]
            case .flipFlop: [ChipTurn(quarter: 3)]
            case .not: [ChipTurn(quarter: 3), ChipTurn(quarter: 1)]
            default: [3, 1].flatMap { q in [false, true].map { ChipTurn(quarter: q, flipped: $0) } }
            }
        }

        /// Its ports, inputs then outputs: the placer's (`CircuitPlacer`) order.
        var ports: [Port] { inputs.map(\.port) + outputs.map(\.port) }

        /// The placer's shapes: `turns`, its ports from its centre.
        var shapes: [CircuitPlacer.Shape] {
            turns.map { turn in
                let size = turn.size(frame.size), t = turn.transform(frame.size)
                return CircuitPlacer.Shape(size: size, ports: ports.map { port in
                    let p = port.point.applying(t)
                    return CircuitPlacer.Port(offset: CGVector(dx: p.x - size.width / 2, dy: p.y - size.height / 2),
                                              facing: turn.apply(port.facing))
                })
            }
        }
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
        var end: End { End(owner: byte, point: .zero, facing: CGVector(dx: left ? 1 : -1, dy: 0)) }
        /// The placer's (`CircuitPlacer`) fixed point.
        var anchor: CircuitPlacer.Anchor { CircuitPlacer.Anchor(point: point, facing: end.facing) }
        /// Its wires leave it into the board.
        var turns: [ChipTurn] { [ChipTurn(quarter: left ? 0 : 2)] }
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
    /// How each box lies as laid out (by id).
    private(set) var laidTurns: [Int: ChipTurn] = [:]
    /// The placer's boxes (in `boxes`' order) and wires, for `turns`.
    private var items: [CircuitPlacer.Item] = []
    private var placerWires: [CircuitPlacer.Wire] = []
    private let orientCache = ChipOrientCache()
    /// Bytes written that are no port here (in the listing, not drawn).
    private(set) var loose = 0

    static let margin: CGFloat = 28
    static let pinColumn: CGFloat = 46
    /// The placer's cells: room for a gate up or down and the wires around it.
    static let cell = CGSize(width: 88, height: 84)
    /// The placer's costs (points): stubs of 16, a wire turned back past
    /// its port as 90 of length, a crossing as 70.
    static let costs = CircuitPlacer.Costs(stub: 16, back: 90, crossing: 70)

    /// The middle of the pins' rows (both sides have them over the same height).
    var middle: CGFloat {
        let ys = pins.map(\.point.y)
        return ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2
    }

    /// The height with the pins in the middle: as much above as below them.
    var balancedHeight: CGFloat { 2 * max(middle, size.height - middle) }

    /// Where a box's centre or a pin is laid out.
    func centre(of id: Int) -> CGPoint? {
        if let b = boxes.first(where: { $0.id == id }) { return CGPoint(x: b.frame.midX, y: b.frame.midY) }
        return pins.first { $0.id == id }?.point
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

        // The wires, their ends in their owners' own frames.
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

        // The grid: cells for half as many again as the boxes take, at
        // least 3 rows, wider than high; the pins in 4 rows a side over it.
        let units = boxes.reduce(0) { n, b in
            let s = b.turns[0].size(b.frame.size)
            return n + Int((s.width / Self.cell.width - 0.05).rounded(.up)) * Int((s.height / Self.cell.height - 0.05).rounded(.up))
        }
        let cells = max(6, units * 3 / 2 + 1)
        let rows = max(3, Int((Double(cells) / 1.8).squareRoot().rounded()))
        let columns = max(2, (cells + rows - 1) / rows)
        let origin = CGPoint(x: Self.margin + Self.pinColumn + 8, y: Self.margin + 8)
        let height = CGFloat(rows) * Self.cell.height
        let right = origin.x + CGFloat(columns) * Self.cell.width + 30
        for k in pins.indices {
            let row = CGFloat(pins[k].left ? pins[k].number - 1 : 8 - pins[k].number)
            pins[k].point = CGPoint(x: pins[k].left ? Self.margin + 10 : right, y: origin.y + (row + 0.5) * height / 4)
        }

        // Placed as the room's prototype is (`CircuitPlacer`).
        let boxIndex = Dictionary(uniqueKeysWithValues: boxes.enumerated().map { ($1.id, $0) })
        let pinIndex = Dictionary(uniqueKeysWithValues: pins.enumerated().map { ($1.byte, $0) })
        func placerEnd(_ e: End) -> CircuitPlacer.End? {
            if let i = boxIndex[e.owner] {
                return boxes[i].ports.firstIndex { $0.point == e.point && $0.facing == e.facing }.map { .item(i, $0) }
            }
            return pinIndex[e.owner].map { .anchor($0) }
        }
        let items = boxes.map { CircuitPlacer.Item(shapes: $0.shapes) }
        let placerWires = wires.compactMap { w in
            placerEnd(w.from).flatMap { a in placerEnd(w.to).map { CircuitPlacer.Wire(a: a, b: $0, net: w.byte) } }
        }
        let grid = CircuitPlacer.Grid(origin: origin, cell: Self.cell, columns: columns, rows: rows)
        let placement = CircuitPlacer(items: items, anchors: pins.map(\.anchor), wires: placerWires, grid: grid, costs: Self.costs).place()
        var laidTurns: [Int: ChipTurn] = [:]
        for i in boxes.indices {
            let c = placement.centres[i]
            boxes[i].frame.origin = CGPoint(x: c.x - boxes[i].frame.width / 2, y: c.y - boxes[i].frame.height / 2)
            laidTurns[boxes[i].id] = boxes[i].turns[placement.shapes[i]]
        }

        let maxX = max(right, boxes.map(\.frame.maxX).max() ?? 0) + Self.margin + 14
        let maxY = ((boxes.map(\.frame.maxY) + pins.map(\.point.y)).max() ?? 100) + Self.margin + 24
        self.size = CGSize(width: maxX, height: maxY)
        self.boxes = boxes
        self.pins = pins
        self.wires = wires
        self.laidTurns = laidTurns
        self.items = items
        self.placerWires = placerWires
        self.loose = loose
    }

    /// A part's box and ports (its frame at the origin), its inputs on the
    /// left, its outputs on the right.  A flip-flop is twice as high as
    /// wide, as the game's, a half (input, state, output) above the other.
    /// A nested chip has its 8 pins as the chip has them: 1-4 down the
    /// left, 8-5 down the right.
    private static func box(_ p: ChipProgram.Part, written: Set<Int>, read: Set<Int>) -> Box {
        func port(_ x: CGFloat, _ y: CGFloat, _ facing: CGFloat, _ label: String? = nil) -> Port {
            Port(point: CGPoint(x: x, y: y), facing: CGVector(dx: facing, dy: 0), label: label)
        }
        switch p.kind {
        case .not:
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: 44, height: 28),
                       inputs: [(p.inputs[0], port(0, 14, -1))], outputs: [(0, port(44, 14, 1))], idle: [])
        case .flipFlop:
            return Box(part: p, frame: CGRect(x: 0, y: 0, width: 30, height: 56),
                       inputs: [(p.inputs[0], port(0, 14, -1)), (p.inputs[1], port(0, 42, -1))],
                       outputs: [(0, port(30, 14, 1)), (1, port(30, 42, 1))], idle: [])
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

    /// How each box lies with the boxes' centres and the pins where
    /// `places` has them (by id): the placer's turns (`CircuitPlacer.orient`)
    /// from those it laid them out with, the wires' length and crossings
    /// as it counts them.  The last answer kept (a hover draws again).
    func turns(at places: [Int: CGPoint]) -> [Int: ChipTurn] {
        let centres = boxes.map { places[$0.id] ?? CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        let anchors = pins.map { CircuitPlacer.Anchor(point: places[$0.id] ?? $0.point, facing: $0.anchor.facing) }
        let key = centres.flatMap { [$0.x, $0.y] } + anchors.flatMap { [$0.point.x, $0.point.y] }
        if let kept = orientCache.answer(key) { return kept }
        let grid = CircuitPlacer.Grid(origin: .zero, cell: Self.cell, columns: 1, rows: 1)
        let placer = CircuitPlacer(items: items, anchors: anchors, wires: placerWires, grid: grid, costs: Self.costs)
        let start = boxes.map { b in b.turns.firstIndex(of: laidTurns[b.id] ?? b.turns[0]) ?? 0 }
        let shapes = placer.orient(centres: centres, shapes: start)
        var turns: [Int: ChipTurn] = [:]
        for (b, s) in zip(boxes, shapes) { turns[b.id] = b.turns[s] }
        orientCache.keep(key, turns)
        return turns
    }
}

/// `ChipLayout.turns`' last answer.
final class ChipOrientCache {
    private var key: [CGFloat] = []
    private var value: [Int: ChipTurn] = [:]

    func answer(_ key: [CGFloat]) -> [Int: ChipTurn]? { key == self.key ? value : nil }

    func keep(_ key: [CGFloat], _ value: [Int: ChipTurn]) {
        self.key = key
        self.value = value
    }
}

/// A chip's schematic (`ChipLayout`) drawn with the values of its bytes now:
/// the wires lit by the byte they write, each gate's output by its inputs,
/// a flip-flop's half that is on, the pins.  Each part turned the way its
/// wires go (`ChipLayout.turns`), again whenever something moved.  The part
/// or pin under the pointer and the part chosen show their wires; a click
/// chooses a part, opens a nested chip, switches a pin of `settable`
/// (others ignore it); a drag moves a part (`moves`, by id, from where
/// the layout has it), the pins stay at the sides, outside the parts.  The
/// board keeps the pins in the middle of its height (at least the view's),
/// growing up and down as parts go beyond, and left and right as they go
/// past the pins (the pins move out with them); while a part is dragged
/// what is in view stays where it is, unless the part goes over the top or
/// out of view left or right: then the view scrolls along with it.  Fits the space it has (between half
/// and one and a half times), then by `zoom`; scrolls if larger.
private struct ChipSchematic: View {
    let slot: ChipSlot
    let layout: ChipLayout
    let zoom: Double
    let chosen: Int?
    /// The pins a click switches (their bytes).
    let settable: Set<Int>
    @Binding var hovered: Int?
    @Binding var moves: [Int: CGSize]
    let click: (Int?) -> Void
    /// The box being dragged, and its move when the drag began.
    @State private var drag: (id: Int, from: CGSize)?
    /// Where the board is scrolled to, as set and as it is.
    @State private var position = ScrollPosition()
    @State private var offset = CGPoint.zero

    /// The layout with the moves and the turns: the parts and pins where they are now.
    private struct Placed {
        struct Part {
            let box: ChipLayout.Box
            let turn: ChipTurn
            /// Turned, on the board.
            let frame: CGRect
            /// From its own frame (as laid out, at the origin) to the board.
            let transform: CGAffineTransform
            var id: Int { box.id }

            init(_ box: ChipLayout.Box, centre: CGPoint, turn: ChipTurn) {
                self.box = box
                self.turn = turn
                let size = turn.size(box.frame.size)
                frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
                transform = turn.transform(box.frame.size).concatenating(CGAffineTransform(translationX: frame.minX, y: frame.minY))
            }

            func point(_ p: CGPoint) -> CGPoint { p.applying(transform) }
        }

        struct Pin {
            let pin: ChipLayout.Pin
            let point: CGPoint
            let facing: CGVector
            var id: Int { pin.byte }
        }

        var parts: [Part] = []
        var pins: [Pin] = []
        var size = CGSize.zero
        /// How far down and right from the layout everything is (the room above and left of it).
        var shift: CGFloat = 0
        var shiftX: CGFloat = 0
        private var partIndex: [Int: Int] = [:], pinIndex: [Int: Int] = [:]

        init(parts: [Part], pins: [Pin], size: CGSize, shift: CGFloat, shiftX: CGFloat) {
            self.parts = parts
            self.pins = pins
            self.size = size
            self.shift = shift
            self.shiftX = shiftX
            for (i, p) in parts.enumerated() { partIndex[p.id] = i }
            for (i, p) in pins.enumerated() { pinIndex[p.id] = i }
        }

        func point(_ end: ChipLayout.End) -> CGPoint {
            if let i = partIndex[end.owner] { return parts[i].point(end.point) }
            return pinIndex[end.owner].map { pins[$0].point } ?? .zero
        }

        func facing(_ end: ChipLayout.End) -> CGVector {
            if let i = partIndex[end.owner] { return parts[i].turn.apply(end.facing) }
            return pinIndex[end.owner].map { pins[$0].facing } ?? end.facing
        }
    }

    /// The parts where they are moved to and the pins, spread over a view of
    /// `view` (in the layout's units) where it is narrower – the pins 5-8 at
    /// its right edge, the parts centred between; where wider as they are
    /// (and it scrolls) –, each side's pins a pin column outside the parts
    /// furthest out that way (the board grows left and right), the pins in the middle of
    /// the height, as much room above them as below (at least half the
    /// view's height each, more where a part goes further), then turned.
    private func placed(in view: CGSize) -> Placed {
        var places: [Int: CGPoint] = [:]
        func moved(_ p: CGPoint, _ id: Int) -> CGPoint {
            let m = moves[id] ?? .zero
            return CGPoint(x: p.x + m.width, y: p.y + m.height)
        }
        for b in layout.boxes { places[b.id] = moved(CGPoint(x: b.frame.midX, y: b.frame.midY), b.id) }
        for p in layout.pins { places[p.id] = p.point }
        let half = Dictionary(uniqueKeysWithValues: layout.boxes.map { ($0.id, max($0.frame.width, $0.frame.height) / 2) })
        let m = ChipLayout.margin
        // The pins stay outside the parts, a pin column from them: the board grows left and right.
        let laidLeft = layout.pins.filter(\.left).map(\.point.x).min() ?? m + 10
        let laidRight = layout.pins.filter { !$0.left }.map(\.point.x).max() ?? layout.size.width - m - 14
        let leftPins = min(laidLeft, (layout.boxes.map { places[$0.id]!.x - half[$0.id]! }.min() ?? .infinity) - ChipLayout.pinColumn)
        let rightPins = max(laidRight, (layout.boxes.map { places[$0.id]!.x + half[$0.id]! }.max() ?? -.infinity) + ChipLayout.pinColumn)
        let width = rightPins - leftPins + 2 * m + 24
        let dx = max(view.width - width, 0)
        let shiftX = m + 10 - leftPins
        let middle = layout.middle
        let above = (places.map { id, p in middle - p.y + (half[id] ?? 0) }.max() ?? 0) + m + 8
        let below = (places.map { id, p in p.y + (half[id] ?? 0) - middle }.max() ?? 0) + m + 24
        let reach = max(above, below, layout.balancedHeight / 2, view.height / 2)
        let shift = reach - middle
        for b in layout.boxes { places[b.id]!.x += shiftX + dx / 2; places[b.id]!.y += shift }
        for p in layout.pins { places[p.id]!.x = (p.left ? leftPins : rightPins + dx) + shiftX; places[p.id]!.y += shift }
        let size = CGSize(width: width + dx, height: 2 * reach)
        let turns = layout.turns(at: places)
        return Placed(parts: layout.boxes.map { Placed.Part($0, centre: places[$0.id]!, turn: turns[$0.id] ?? ChipTurn()) },
                      pins: layout.pins.map { Placed.Pin(pin: $0, point: places[$0.id]!,
                                                         facing: (turns[$0.id] ?? $0.turns[0]).direction) },
                      size: size, shift: shift, shiftX: shiftX)
    }

    var body: some View {
        GeometryReader { geo in
            board(in: geo.size)
        }
        .coordinateSpace(.named(Self.space))
        .background(ChipColours.board)
    }

    /// The board in a view of `view`'s size, scaled to fit and scrolling.
    /// (Split up so that older compilers type-check it in time.)
    private func board(in view: CGSize) -> some View {
        let fit: CGFloat = min(view.width / layout.size.width, view.height / layout.balancedHeight)
        let scale: CGFloat = min(max(fit, 0.5), 1.5) * zoom
        // A point short of the view, so that rounding brings no scroller.
        let inner = CGSize(width: max(view.width - 1, 0) / scale, height: max(view.height - 1, 0) / scale)
        let placed: Placed = placed(in: inner)
        let dragged: Placed.Part? = drag.flatMap { d in placed.parts.first { $0.id == d.id } }
        let keys: [CGFloat] = followKeys(placed, dragged)
        return ScrollView([.horizontal, .vertical]) {
            canvas(placed, scale: scale, view: view)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { offset = $1 }
        .onChange(of: keys) { old, new in
            follow(old, new, dragged: dragged, placed: placed, scale: scale, view: view)
        }
    }

    /// The board's canvas, hovered, clicked and dragged on.
    private func canvas(_ placed: Placed, scale: CGFloat, view: CGSize) -> some View {
        Canvas { ctx, _ in
            ctx.scaleBy(x: scale, y: scale)
            draw(placed, &ctx)
        }
        .frame(width: placed.size.width * scale, height: placed.size.height * scale)
        .contentShape(Rectangle())
        .onContinuousHover { phase in hover(phase, scale: scale, placed) }
        .onTapGesture { p in click(item(at: p, scale: scale, placed)) }
        .gesture(dragGesture(scale: scale, placed))
        .frame(minWidth: view.width, minHeight: view.height, alignment: .topLeading)
    }

    private func hover(_ phase: HoverPhase, scale: CGFloat, _ placed: Placed) {
        guard drag == nil else { return }
        switch phase {
        case .active(let p): hovered = item(at: p, scale: scale, placed)
        case .ended: hovered = nil
        }
    }

    private func dragGesture(scale: CGFloat, _ placed: Placed) -> some Gesture {
        // In the view's space, not the board's: the board moves under a drag as it grows and scrolls.
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { g in move(g, scale: scale, placed) }
            .onEnded { _ in drag = nil }
    }

    /// What the view follows during a drag: the board's shifts and the dragged part's edges.
    private func followKeys(_ placed: Placed, _ dragged: Placed.Part?) -> [CGFloat] {
        let frame: CGRect = dragged?.frame ?? .zero
        return [placed.shift, frame.minY, placed.shiftX, frame.minX, frame.maxX]
    }

    /// What is in view stays (the board grew or shrank above or left of it), but not the
    /// part dragged over the top, or out of view left or right: the view goes along.
    private func follow(_ old: [CGFloat], _ new: [CGFloat], dragged: Placed.Part?, placed: Placed,
                        scale: CGFloat, view: CGSize) {
        guard let dragged else { return }
        var y: CGFloat = offset.y + (new[0] - old[0]) * scale
        y = min(y, (new[1] - ChipLayout.margin) * scale)
        y = max(min(y, placed.size.height * scale - view.height), 0)
        var x: CGFloat = offset.x + (new[2] - old[2]) * scale
        x = max(x, (dragged.frame.maxX + ChipLayout.pinColumn) * scale - view.width)
        x = min(x, (dragged.frame.minX - ChipLayout.pinColumn) * scale)
        x = max(min(x, placed.size.width * scale - view.width), 0)
        if abs(y - offset.y) > 0.5 || abs(x - offset.x) > 0.5 { position.scrollTo(x: x, y: y) }
    }

    private static let space = "chipBoard"

    /// The pin or part at `p` (in the board's points).
    private func item(at p: CGPoint, scale: CGFloat, _ placed: Placed) -> Int? {
        let q = CGPoint(x: p.x / scale, y: p.y / scale)
        if let pin = placed.pins.first(where: { hypot($0.point.x - q.x, $0.point.y - q.y) <= 12 }) { return pin.id }
        return placed.parts.first { $0.frame.insetBy(dx: -4, dy: -4).contains(q) }?.id
    }

    /// Moves the part the drag began on, any way (the board grows); one begun on a pin (or nothing)
    /// moves nothing.  `g` is in the view's space, the board scrolled by `offset`.
    private func move(_ g: DragGesture.Value, scale: CGFloat, _ placed: Placed) {
        if drag == nil {
            let start = CGPoint(x: g.startLocation.x + offset.x, y: g.startLocation.y + offset.y)
            guard let id = item(at: start, scale: scale, placed),
                  layout.boxes.contains(where: { $0.id == id }) else { return }
            drag = (id, moves[id] ?? .zero)
            hovered = id
        }
        guard let drag else { return }
        moves[drag.id] = CGSize(width: drag.from.width + g.translation.width / scale,
                                height: drag.from.height + g.translation.height / scale)
    }

    private func draw(_ placed: Placed, _ ctx: inout GraphicsContext) {
        let focus = hovered ?? chosen
        let lit = { (w: ChipLayout.Wire) in focus != nil && (w.from.owner == focus || w.to.owner == focus) }
        // Routed together, clear of each other (a byte's wires one net), whatever is lit.
        let routes = Self.router.routeAll(layout.wires.map { w in
            WireRouter.Ends(a: placed.point(w.from), da: Self.direction(placed.facing(w.from)),
                            b: placed.point(w.to), db: Self.direction(placed.facing(w.to)), net: w.byte)
        })
        // Off wires under on ones, the focused part's on top.
        for (w, route) in zip(layout.wires, routes).sorted(by: { order($0.0, lit($0.0)) < order($1.0, lit($1.0)) }) {
            let on = slot.value(w.byte) != 0
            let colour = lit(w) ? (on ? ChipColours.on : Color.accentColor) : ChipColours.of(slot.value(w.byte))
            let to = placed.point(w.to)
            ctx.stroke(path(route),
                       with: .color(colour.opacity(focus == nil || lit(w) ? 1 : 0.55)),
                       style: StrokeStyle(lineWidth: lit(w) ? 2.4 : on ? 1.8 : 1.2, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: to.x - 2, y: to.y - 2, width: 4, height: 4)), with: .color(colour))
        }
        for p in placed.parts { draw(p, &ctx, focused: p.id == focus, chosen: p.id == chosen) }
        for pin in placed.pins { draw(pin, &ctx, focused: pin.id == focus, settable: settable.contains(pin.id)) }
        if layout.loose > 0 {
            ctx.draw(Text("\(layout.loose) wires to bytes not drawn (see the listing)").font(.caption2).foregroundStyle(ChipColours.label),
                     at: CGPoint(x: 8, y: 6), anchor: .topLeading)
        }
    }

    private func order(_ w: ChipLayout.Wire, _ lit: Bool) -> Int { lit ? 2 : slot.value(w.byte) }

    /// The chip view's routing (the room's wires' router, `WireRouter`):
    /// stubs of 16, a bend as 20 of length, off other wires by 6.
    private static let router = WireRouter(stubX: 16, stubY: 16, bendCost: 20, gapX: 6, gapY: 6)

    /// The way an end faces (zero: any).  In the view's coordinates (y
    /// down) a direction is only its step: `.up` goes down.
    private static func direction(_ v: CGVector) -> PinDirection {
        v.dx > 0.5 ? .right : v.dx < -0.5 ? .left : v.dy > 0.5 ? .up : v.dy < -0.5 ? .down : .none
    }

    /// A wire along `points` (`router`'s), its corners rounded.
    private func path(_ points: [CGPoint]) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        p.move(to: first)
        for i in points.indices.dropFirst() {
            if i < points.count - 1 {
                // Round a corner by at most half its shorter segment.
                let a = points[i - 1], c = points[i], b = points[i + 1]
                let r = min(4, abs(c.x - a.x + c.y - a.y) / 2, abs(b.x - c.x + b.y - c.y) / 2)
                p.addArc(tangent1End: c, tangent2End: b, radius: r)
            } else {
                p.addLine(to: points[i])
            }
        }
        return p
    }

    /// A part, drawn in its own frame turned onto the board; its texts upright.
    private func draw(_ placed: Placed.Part, _ ctx: inout GraphicsContext, focused: Bool, chosen: Bool) {
        let b = placed.box, part = b.part, r = CGRect(origin: .zero, size: b.frame.size), frame = placed.frame
        let outline = chosen ? Color.accentColor : focused ? Color.white : ChipColours.line
        let width: CGFloat = chosen || focused ? 2 : 1.2
        var own = ctx
        own.concatenate(placed.transform)
        func v(_ k: Int) -> Int { slot.value(part.inputs[k]) }
        switch part.kind {
        case .chip:
            let body = Path(roundedRect: r, cornerRadius: 4)
            own.fill(body, with: .color(ChipColours.body))
            own.stroke(body, with: .color(outline), lineWidth: width)
            var notch = Path()
            notch.addArc(center: CGPoint(x: r.midX, y: r.minY), radius: 6, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            own.stroke(notch, with: .color(outline), lineWidth: 1)
            ctx.draw(ChipNameText.text(part.name, size: ChipNameText.captionSize, bold: true).foregroundStyle(ChipColours.line), at: CGPoint(x: frame.midX, y: frame.midY))
            let used = b.inputs.map { ($0.byte, $0.port, true) } + b.outputs.map { ($0.key, $0.port, true) }
            for (byte, port, wired) in used + b.idle.map({ ($0.byte, $0.port, false) }) {
                let p = port.point
                let colour = wired ? ChipColours.of(slot.value(byte)) : Color(white: 0.4).opacity(0.5)
                own.fill(Path(CGRect(x: port.facing.dx < 0 ? p.x - 1 : p.x - 5, y: p.y - 3, width: 6, height: 6)), with: .color(colour))
                if let label = port.label {
                    ctx.draw(Text(label).font(.system(size: 9).monospaced()).foregroundStyle(ChipColours.label.opacity(wired ? 1 : 0.5)),
                             at: placed.point(CGPoint(x: p.x - port.facing.dx * 11, y: p.y)))
                }
            }
        case .flipFlop:
            let body = Path(roundedRect: r, cornerRadius: 3)
            own.fill(body, with: .color(ChipColours.body))
            for (k, s) in part.state.enumerated() where slot.value(s) != 0 {
                let half = CGRect(x: r.minX, y: r.minY + CGFloat(k) * r.height / 2, width: r.width, height: r.height / 2)
                own.fill(Path(roundedRect: half.insetBy(dx: 2, dy: 2), cornerRadius: 2), with: .color(ChipColours.on.opacity(0.45)))
            }
            own.stroke(body, with: .color(outline), lineWidth: width)
            var middle = Path()
            middle.move(to: CGPoint(x: r.minX, y: r.midY))
            middle.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            own.stroke(middle, with: .color(outline.opacity(0.6)), lineWidth: 0.8)
            ctx.draw(Text("FF").font(.caption2.bold()).foregroundStyle(ChipColours.line), at: CGPoint(x: frame.midX, y: frame.midY))
            for (k, output) in b.outputs.enumerated() {
                stub(output.port.point, value: slot.value(part.state[k]), &own)
            }
        default:
            let out = slot.output(of: part)
            let shape = gate(part.kind, in: r)
            own.fill(shape, with: .color(out != 0 ? ChipColours.on.opacity(0.3) : ChipColours.body))
            own.stroke(shape, with: .color(outline), lineWidth: width)
            if part.kind == .xor {
                var extra = Path()
                extra.move(to: CGPoint(x: r.minX - 5, y: r.minY))
                extra.addQuadCurve(to: CGPoint(x: r.minX - 5, y: r.maxY), control: CGPoint(x: r.minX + 6, y: r.midY))
                own.stroke(extra, with: .color(outline), lineWidth: width)
            }
            if let output = b.outputs.first { stub(output.port.point, value: out, &own) }
        }
        for (k, input) in b.inputs.enumerated() where part.kind != .chip {
            let p = input.port.point
            own.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(ChipColours.of(v(k))))
        }
        if part.kind != .chip {
            // Its name on a side without ports: below, or right of it turned a quarter.
            let label = ChipNameText.text(part.name, size: 9).foregroundStyle(ChipColours.label)
            if placed.turn.quarter % 2 == 0 {
                ctx.draw(label, at: CGPoint(x: frame.midX, y: frame.maxY + 3), anchor: .top)
            } else {
                ctx.draw(label, at: CGPoint(x: frame.maxX + 4, y: frame.midY), anchor: .leading)
            }
        }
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
    /// unused), in or out below; one a click switches (`settable`) with a
    /// dashed ring around.
    private func draw(_ placed: Placed.Pin, _ ctx: inout GraphicsContext, focused: Bool, settable: Bool) {
        let pin = placed.pin, p = placed.point, value = slot.value(pin.byte), used = pin.input != nil
        let circle = Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
        let outline = focused ? Color.white : ChipColours.line
        ctx.opacity = used ? 1 : 0.4
        ctx.fill(circle, with: .color(value != 0 ? ChipColours.on : ChipColours.body))
        ctx.stroke(circle, with: .color(outline), lineWidth: focused ? 2 : 1.2)
        if settable {
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 12.5, y: p.y - 12.5, width: 25, height: 25)),
                       with: .color(focused ? Color.white : ChipColours.label), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
        }
        ctx.draw(Text("\(pin.number)").font(.caption2.bold().monospaced()).foregroundStyle(value != 0 ? .black : ChipColours.line), at: p)
        ctx.draw(Text(pin.input.map { $0 ? "in" : "out" } ?? "unused").font(.system(size: 9)).foregroundStyle(ChipColours.label),
                 at: CGPoint(x: p.x, y: p.y + (settable ? 14 : 12)), anchor: .top)
        ctx.opacity = 1
    }
}
