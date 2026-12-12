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
/// the unused too), and its gates, flip-flops and nested chips in columns
/// between them, each one column past the parts that feed it (the longest
/// path from the inputs, the wires that go back – feedback – left out),
/// each column ordered by where its wires come from and go to (barycentres,
/// a few sweeps).  The wires are the parts' outputs and the nodes: each from
/// an end (a box's port, a pin) to a byte it writes.  An end is kept by its
/// owner, so that a box or a pin moved takes its wires along; and the way a
/// part is turned follows where its wires go (`turns`).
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

        /// The ways it can be turned, as laid out first: a nested chip and
        /// a NOT gate turned only, the others also mirrored.
        var turns: [ChipTurn] {
            let mirrored = part.kind != .chip && part.kind != .not
            return (0 ..< 4).flatMap { q in (mirrored ? [false, true] : [false]).map { ChipTurn(quarter: q, flipped: $0) } }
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
        /// As laid out: its wires leave it into the board; else any way.
        var turns: [ChipTurn] { (0 ..< 4).map { ChipTurn(quarter: ((left ? 0 : 2) + $0) % 4) } }
    }

    struct Wire: Identifiable {
        let id: Int
        let from: End
        let to: End
        /// The byte it writes, whose value it shows.
        let byte: Int
    }

    /// A wire seen from one of its ends (`mine`): its other end, and how
    /// much the way it leaves counts (from an output double).
    struct Tie {
        let mine: End
        let far: End
        let weight: CGFloat
    }

    private(set) var size = CGSize(width: 200, height: 120)
    private(set) var boxes: [Box] = []
    private(set) var pins: [Pin] = []
    private(set) var wires: [Wire] = []
    /// The wires at each box and pin, by its id.
    private(set) var ties: [Int: [Tie]] = [:]
    /// Bytes written that are no port here (in the listing, not drawn).
    private(set) var loose = 0

    static let margin: CGFloat = 28
    static let pinColumn: CGFloat = 46
    static let columnGap: CGFloat = 96
    static let rowGap: CGFloat = 26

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
        var ties: [Int: [Tie]] = [:]
        for w in wires where w.from.owner != w.to.owner {
            ties[w.from.owner, default: []].append(Tie(mine: w.from, far: w.to, weight: 2))
            ties[w.to.owner, default: []].append(Tie(mine: w.to, far: w.from, weight: 1))
        }

        let maxX = max(right, boxes.map(\.frame.maxX).max() ?? 0) + Self.margin + 14
        let maxY = ((boxes.map(\.frame.maxY) + pins.map(\.point.y)).max() ?? 100) + Self.margin + 24
        self.size = CGSize(width: maxX, height: maxY)
        self.boxes = boxes
        self.pins = pins
        self.wires = wires
        self.ties = ties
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

    /// How each box is turned and each pin's wires leave it, the boxes'
    /// centres and the pins where `places` has them (by id).  Of the turns
    /// a box can take (`Box.turns`), the one with the fewest wires leaving
    /// a port backwards – away from the way the port faces –, those from
    /// its outputs counting double; then the one its wires bend least
    /// from; a tie keeps it as laid out.  A pin likewise (`Pin.turns`).
    /// Two rounds: first towards the centres of what is at the wires'
    /// other ends, then towards their ports as the first round turned them.
    func turns(at places: [Int: CGPoint]) -> [Int: ChipTurn] {
        var boxOf: [Int: Box] = [:], pinOf: [Int: Pin] = [:]
        for b in boxes { boxOf[b.id] = b }
        for p in pins { pinOf[p.id] = p }
        /// Where `end` is and the way it faces with its owner turned `turn`.
        func port(_ end: End, _ turn: ChipTurn) -> (point: CGPoint, facing: CGVector)? {
            guard let at = places[end.owner] else { return nil }
            guard let box = boxOf[end.owner] else { return (at, turn.direction) }
            let size = box.frame.size, turned = turn.size(size)
            let p = end.point.applying(turn.transform(size))
            return (CGPoint(x: at.x - turned.width / 2 + p.x, y: at.y - turned.height / 2 + p.y), turn.apply(end.facing))
        }
        func choices(_ id: Int) -> [ChipTurn] { boxOf[id]?.turns ?? pinOf[id]?.turns ?? [ChipTurn()] }
        var turns: [Int: ChipTurn] = [:]
        for round in 0 ..< 2 {
            var next: [Int: ChipTurn] = [:]
            for (id, ties) in ties {
                let options = choices(id)
                var best = options[0], least = CGFloat.infinity
                for (k, turn) in options.enumerated() {
                    var cost: CGFloat = k == 0 ? 0 : 0.001
                    for tie in ties {
                        guard let mine = port(tie.mine, turn) else { continue }
                        let far = round == 0 ? places[tie.far.owner]
                            : port(tie.far, turns[tie.far.owner] ?? choices(tie.far.owner)[0])?.point
                        guard let far else { continue }
                        let dx = far.x - mine.point.x, dy = far.y - mine.point.y, length = hypot(dx, dy)
                        guard length > 1 else { continue }
                        let cos = (mine.facing.dx * dx + mine.facing.dy * dy) / length
                        cost += tie.weight * ((cos < -0.05 ? 4 : 0) + (1 - cos) / 2)
                    }
                    if cost < least {
                        least = cost
                        best = turn
                    }
                }
                next[id] = best
            }
            turns = next
        }
        return turns
    }
}

/// A chip's schematic (`ChipLayout`) drawn with the values of its bytes now:
/// the wires lit by the byte they write, each gate's output by its inputs,
/// a flip-flop's half that is on, the pins.  Each part turned the way its
/// wires go (`ChipLayout.turns`), again whenever something moved.  The part
/// or pin under the pointer and the part chosen show their wires; a click
/// chooses a part, opens a nested chip, switches a pin of `settable`
/// (others ignore it); a drag moves a part (`moves`, by id, from where
/// the layout has it), the pins stay where the layout has them.  The
/// board keeps the pins in the middle of its height (at least the view's),
/// growing up and down as parts go beyond; while a part is dragged what
/// is in view stays where it is, unless the part goes over the top: then
/// the view scrolls along with it.  Fits the space it has (between half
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
        /// How far down from the layout everything is (the room above it).
        var shift: CGFloat = 0
        private var partIndex: [Int: Int] = [:], pinIndex: [Int: Int] = [:]

        init(parts: [Part], pins: [Pin], size: CGSize, shift: CGFloat) {
            self.parts = parts
            self.pins = pins
            self.size = size
            self.shift = shift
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
    /// (and it scrolls, growing to the right) –, the pins in the middle of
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
        let ends = places.map { id, p in CGPoint(x: p.x + (half[id] ?? 0), y: p.y + (half[id] ?? 0)) }
        let width = max(layout.size.width, (ends.map(\.x).max() ?? 0) + m + 14)
        let dx = max(view.width - width, 0)
        let middle = layout.middle
        let above = (places.map { id, p in middle - p.y + (half[id] ?? 0) }.max() ?? 0) + m + 8
        let below = (places.map { id, p in p.y + (half[id] ?? 0) - middle }.max() ?? 0) + m + 24
        let reach = max(above, below, layout.balancedHeight / 2, view.height / 2)
        let shift = reach - middle
        for b in layout.boxes { places[b.id]!.x += dx / 2; places[b.id]!.y += shift }
        for p in layout.pins { places[p.id]!.x += p.left ? 0 : dx; places[p.id]!.y += shift }
        let size = CGSize(width: width + dx, height: 2 * reach)
        let turns = layout.turns(at: places)
        return Placed(parts: layout.boxes.map { Placed.Part($0, centre: places[$0.id]!, turn: turns[$0.id] ?? ChipTurn()) },
                      pins: layout.pins.map { Placed.Pin(pin: $0, point: places[$0.id]!,
                                                         facing: (turns[$0.id] ?? $0.turns[0]).direction) },
                      size: size, shift: shift)
    }

    var body: some View {
        GeometryReader { geo in
            let fit = min(geo.size.width / layout.size.width, geo.size.height / layout.balancedHeight)
            let scale = min(max(fit, 0.5), 1.5) * zoom
            // A point short of the view, so that rounding brings no scroller.
            let placed = placed(in: CGSize(width: max(geo.size.width - 1, 0) / scale, height: max(geo.size.height - 1, 0) / scale))
            let dragged = drag.flatMap { d in placed.parts.first { $0.id == d.id } }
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
                    // In the view's space, not the board's: the board moves under a drag as it grows and scrolls.
                    DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
                        .onChanged { g in move(g, scale: scale, placed) }
                        .onEnded { _ in drag = nil }
                )
                .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .topLeading)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { offset = $1 }
            .onChange(of: [placed.shift, dragged?.frame.minY ?? 0]) { old, new in
                guard dragged != nil else { return }
                // What is in view stays (the board grew or shrank above it), but not the part dragged over the top.
                var y = offset.y + (new[0] - old[0]) * scale
                y = min(y, (new[1] - ChipLayout.margin) * scale)
                y = max(min(y, placed.size.height * scale - geo.size.height), 0)
                if abs(y - offset.y) > 0.5 { position.scrollTo(x: offset.x, y: y) }
            }
        }
        .coordinateSpace(.named(Self.space))
        .background(ChipColours.board)
    }

    private static let space = "chipBoard"

    /// The pin or part at `p` (in the board's points).
    private func item(at p: CGPoint, scale: CGFloat, _ placed: Placed) -> Int? {
        let q = CGPoint(x: p.x / scale, y: p.y / scale)
        if let pin = placed.pins.first(where: { hypot($0.point.x - q.x, $0.point.y - q.y) <= 12 }) { return pin.id }
        return placed.parts.first { $0.frame.insetBy(dx: -4, dy: -4).contains(q) }?.id
    }

    /// Moves the part the drag began on, no further left than the board's
    /// edge (up and down the board grows); one begun on a pin (or nothing)
    /// moves nothing.  `g` is in the view's space, the board scrolled by `offset`.
    private func move(_ g: DragGesture.Value, scale: CGFloat, _ placed: Placed) {
        if drag == nil {
            let start = CGPoint(x: g.startLocation.x + offset.x, y: g.startLocation.y + offset.y)
            guard let id = item(at: start, scale: scale, placed),
                  layout.boxes.contains(where: { $0.id == id }) else { return }
            drag = (id, moves[id] ?? .zero)
            hovered = id
        }
        guard let drag, let base = layout.centre(of: drag.id) else { return }
        let low = layout.boxes.first { $0.id == drag.id }.map { 4 + max($0.frame.width, $0.frame.height) / 2 } ?? 4
        moves[drag.id] = CGSize(width: max(drag.from.width + g.translation.width / scale, low - base.x),
                                height: drag.from.height + g.translation.height / scale)
    }

    private func draw(_ placed: Placed, _ ctx: inout GraphicsContext) {
        let focus = hovered ?? chosen
        let lit = { (w: ChipLayout.Wire) in focus != nil && (w.from.owner == focus || w.to.owner == focus) }
        // Off wires under on ones, the focused part's on top.
        for w in layout.wires.sorted(by: { order($0, lit($0)) < order($1, lit($1)) }) {
            let on = slot.value(w.byte) != 0
            let colour = lit(w) ? (on ? ChipColours.on : Color.accentColor) : ChipColours.of(slot.value(w.byte))
            let to = placed.point(w.to)
            ctx.stroke(path(from: placed.point(w.from), placed.facing(w.from), to: to, placed.facing(w.to)),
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

    /// A wire leaving `from` the way `out` and coming into `to` from the way
    /// `into` (the way that end faces); round the side – below ends facing
    /// sideways, right of ends facing up or down – if each faces away from
    /// the other.
    private func path(from: CGPoint, _ out: CGVector, to: CGPoint, _ into: CGVector) -> Path {
        func step(_ p: CGPoint, _ v: CGVector, _ k: CGFloat) -> CGPoint { CGPoint(x: p.x + v.dx * k, y: p.y + v.dy * k) }
        let delta = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        let ahead = out.dx * delta.dx + out.dy * delta.dy, behind = into.dx * delta.dx + into.dy * delta.dy
        var p = Path()
        p.move(to: from)
        if abs(out.dx + into.dx) < 0.01 && abs(out.dy + into.dy) < 0.01 && ahead <= 4 {
            let sideways = abs(out.dx) > 0.5
            let level = sideways ? max(from.y, to.y) + 30 : max(from.x, to.x) + 30
            func round(_ q: CGPoint) -> CGPoint { sideways ? CGPoint(x: q.x, y: level) : CGPoint(x: level, y: q.y) }
            let a = step(from, out, 30), b = step(to, into, 30)
            p.addCurve(to: round(step(from, out, 18)), control1: a, control2: round(a))
            p.addLine(to: round(step(to, into, 18)))
            p.addCurve(to: to, control1: round(b), control2: b)
        } else {
            p.addCurve(to: to, control1: step(from, out, max(24, abs(ahead) / 2)), control2: step(to, into, max(24, abs(behind) / 2)))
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
