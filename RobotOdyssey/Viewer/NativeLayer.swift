import Apple2Kit
import SwiftUI
#if os(macOS)
typealias PlatformFont = NSFont
#else
typealias PlatformFont = UIFont
#endif

/// The fonts the native layer's texts can take: monospaced ones, as the
/// game's letters are, which macOS has (`NativeLayer.font`: SF Mono Medium,
/// till a settings menu chooses).
enum TextFont: String, CaseIterable, Identifiable {
    case sfMono = "SF Mono", sfMonoMedium = "SF Mono Medium", menlo = "Menlo", monaco = "Monaco"
    case ptMono = "PT Mono", andaleMono = "Andale Mono", courierNew = "Courier New"

    var id: String { rawValue }

    func font(size: CGFloat) -> PlatformFont {
        switch self {
        case .sfMono: return .monospacedSystemFont(ofSize: size, weight: .regular)
        case .sfMonoMedium: return .monospacedSystemFont(ofSize: size, weight: .medium)
        default:
            let name = [TextFont.menlo: "Menlo-Regular", .monaco: "Monaco", .ptMono: "PTMono-Regular",
                        .andaleMono: "AndaleMono", .courierNew: "CourierNewPSMT"][self]
            return name.flatMap { PlatformFont(name: $0, size: size) } ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }

    /// The size whose capitals are `cap` high and whose letters (the zero's
    /// advance) are at most `width` wide, in points.
    func size(cap: CGFloat, width: CGFloat) -> CGFloat {
        let m = metrics
        return min(cap / m.cap, width / m.advance)
    }

    /// The font the arrows (← → ↑ ↓ and the shafts) come from with this one:
    /// SF Mono's, the clearest at this size, in every font (Menlo's are
    /// small, Monaco has no ← ↑).
    var arrows: TextFont { self == .sfMono ? .sfMono : .sfMonoMedium }

    /// How much lower than the font puts them its ← and → are drawn, per
    /// point: onto the line its ─ (an arrow's shaft) lies on, so an arrow
    /// and its shaft make one line (SF Mono's → is 0.75 lines above it).
    var arrowDrop: CGFloat { metrics.drop }

    /// Cap height, advance and arrow drop per point.
    private var metrics: (cap: CGFloat, advance: CGFloat, drop: CGFloat) {
        if let m = TextFont.metrics[self] { return m }
        let f = font(size: 100)
        let advance = NSAttributedString(string: "0", attributes: [.font: f]).size().width
        // A glyph's ink's middle, in the font's own glyph (0 where it has none).
        func middle(_ c: Character) -> CGFloat {
            var chars = Array(String(c).utf16), glyphs = [CGGlyph](repeating: 0, count: chars.count)
            guard CTFontGetGlyphsForCharacters(f as CTFont, &chars, &glyphs, chars.count) else { return 0 }
            return CTFontGetBoundingRectsForGlyphs(f as CTFont, .default, &glyphs, nil, 1).midY
        }
        let m = (cap: f.capHeight / 100, advance: advance / 100, drop: (middle("→") - middle("─")) / 100)
        TextFont.metrics[self] = m
        return m
    }

    private static var metrics: [TextFont: (cap: CGFloat, advance: CGFloat, drop: CGFloat)] = [:]
}

/// The colours of the chip views: a byte on in the screen's orange (as the
/// game's active parts, `Screen.hiresRGB[3]`), off grey, on a dark board
/// like the game's screen.  The room's wires carrying current take `on`
/// too (`WireLayer`).
enum ChipColours {
    static let on: Color = {
        let rgb = Screen.hiresRGB[3]
        return Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
    }()
    static let off = Color(white: 0.42)
    static let board = Color(white: 0.09)
    static let line = Color(white: 0.85)
    static let body = Color(white: 0.17)
    static let label = Color(white: 0.62)
    static func of(_ value: Int) -> Color { value != 0 ? on : off }
}

/// What the canvas draws over the page (`PageLayers`): the natives' texts
/// and wires, and the sprites' layer (the sprites and the robots) as an image made
/// once per frame, as the Apple shows it in the screen's style: colour
/// fringes, gaps and the half-pixel shift as the Apple's (green on the
/// monochrome screen), only the dots the code drew there (cleared or set, black
/// too; not those it passed through as they were), in
/// colours as on the one page with the layers under it (Apple2Kit's
/// `Screen.images`).
nonisolated struct NativeDrawing: Equatable {
    let texts: [DrawnText]
    let wires: [DrawnWire]
    /// The sprites' layer's lines with anything on them, as an image, and which lines they are.
    let page: (image: CGImage, lines: Range<Int>)?

    static let empty = NativeDrawing(texts: [], wires: [], page: nil)

    var isEmpty: Bool { texts.isEmpty && wires.isEmpty && page == nil }

    init(texts: [DrawnText], wires: [DrawnWire], page: (image: CGImage, lines: Range<Int>)?) {
        self.texts = texts
        self.wires = wires
        self.page = page
    }

    static func == (a: NativeDrawing, b: NativeDrawing) -> Bool {
        a.texts == b.texts && a.wires == b.wires && a.page?.image === b.page?.image && a.page?.lines == b.page?.lines
    }
}

/// The texts and the sprites' layer of a page (`NativeDrawing`), drawn by
/// the Mac over the page (the Apple's pixels without the natives'
/// drawings), in the engine's coordinates scaled to the canvas:
///
/// * **Texts** (DRAW_TEXT, DRAW_BIG_TEXT; the loader's CHAR_OUT) in a modern
///   font (`font`): each letter in its cell (7 screen pixels, big text 14),
///   its capitals as high as the Apple's (7 lines, big text 14) on the
///   Apple's baseline (above the descenders' line, two for big text).
///   Normal text is white, big text in its colour; green on the monochrome
///   screen.  The letters are drawn as `DrawnText.characters` makes them:
///   the Apple's signs as what they are, an arrow's shaft a line through the
///   cells (the font's ─ widened), an accent another text draws over a
///   letter in the accented letter.  The arrows and shafts come from SF Mono
///   (`TextFont.arrows`), ← and → lowered onto their shafts' line.
/// * Over them the **wires** (DRAW_WIRES, DRAW_SOLDER_WIRE), each out of
///   its pins (`DrawnWire`): as thick as the Apple's lines (a line high, a
///   colour pixel wide), in their colour, the corners rounded as in the
///   chip view.
/// * Over them the **sprites' layer**: the sprites (DRAW_SPRITE) and the
///   robots (DRAW_ROBOTS) as their code drew them on
///   it, the dots it cleared or set opaque (black too), the rest transparent:
///   the dots its masks passed through (`Apple2Machine.passedDots`) too.
///
/// The texts are a view of their own (`TextLayer`), redrawn only when they
/// change; the sprites' layer, which changes tick by tick, is an image the
/// GPU scales, as the page's: not drawn into a Canvas the size of the window
/// (a CPU bitmap, all of it drawn again with every new page).
/// A room as the canvas shows it: the page, under the texts and the wires
/// (`Screen.images`, groups `PageLayers.shown`), and what the Mac draws
/// over it (`NativeDrawing`).  The thumbnails show it the same way
/// (`RoomImage`).
nonisolated struct RoomPicture {
    let image: CGImage
    let natives: NativeDrawing

    init(image: CGImage, natives: NativeDrawing) {
        self.image = image
        self.natives = natives
    }

    /// `frame` as the canvas shows it, without the layers in `hidden`
    /// (`PageLayers.screen(_:hiding:)`, `ViewerModel.hiddenLayers`).
    init?(_ frame: PageFrame, style: Screen.Style, hiding hidden: Set<UInt8> = []) {
        let screen = PageLayers.screen(frame.screen, hiding: hidden)
        let images = Screen.images(screen, groups: PageLayers.shown, style: style)
        guard let page = images[0]?.image else { return nil }
        let texts = hidden.contains(PageLayers.textLayer) ? [] : frame.texts
        let wires = hidden.contains(PageLayers.wires) ? [] : frame.wires
        self.init(image: page, natives: NativeDrawing(texts: texts, wires: wires, page: images[1]))
    }

    /// The same picture: the same images, texts and wires.
    func isSame(as other: RoomPicture) -> Bool {
        image === other.image && natives == other.natives
    }
}

struct NativeLayer: View {
    /// The texts' font.
    static let font = TextFont.sfMonoMedium

    let natives: NativeDrawing
    let style: Screen.Style
    /// The canvas's size.
    let size: CGSize
    /// How the sprites' layer is scaled: the Apple's pixels on the canvas,
    /// smoothed in a thumbnail (`RoomImage`).
    var interpolation: Image.Interpolation = .none

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !natives.texts.isEmpty {
                TextLayer(texts: natives.texts, style: style)
                    .equatable()
                    .frame(width: size.width, height: size.height)
            }
            if !natives.wires.isEmpty {
                WireLayer(wires: natives.wires, style: style)
                    .equatable()
                    .frame(width: size.width, height: size.height)
            }
            if let page = natives.page {
                let lineHeight = size.height / CGFloat(HiresScreen.height)
                Image(decorative: page.image, scale: 1)
                    .interpolation(interpolation)
                    .resizable()
                    .frame(width: size.width, height: CGFloat(page.lines.count) * lineHeight)
                    .offset(y: CGFloat(page.lines.lowerBound) * lineHeight)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// `NativeLayer`'s wires, equatable on them and the style: the Canvas draws
/// again only when they change.  As thick as before: a horizontal segment
/// a screen line high, a vertical one two dots wide (a unit, a colour
/// pixel), square ends; drawn as the
/// chip view's wires, its corners rounded (3 dots / 3 lines, at most half
/// the shorter segment).  A wire carrying current is the screen's orange
/// (`ChipColours.on`), half a dot to the right as the blue pins; the
/// others in their colour, a palette bit showing them half a dot to the
/// right, as on the Apple.  Through the pins: on the edge between screen
/// lines 190 - y and 191 - y (a pin two lines high), out of a chip's pin
/// (one line) in the middle of line 191 - y.  Green on the monochrome screen.
private struct WireLayer: View, Equatable {
    let wires: [DrawnWire]
    let style: Screen.Style

    /// A corner's radius: in units (x, two dots) and lines (y).
    private static let radius = CGSize(width: 1, height: 2)

    var body: some View {
        Canvas { context, size in
            var context = context
            // Units across (two dots each), lines down: a stroke 1 wide is a
            // unit wide vertically and a line high horizontally.
            context.scaleBy(x: 2 * size.width / CGFloat(HiresScreen.width), y: size.height / CGFloat(HiresScreen.height))
            let style = StrokeStyle(lineWidth: 1, lineCap: .square, lineJoin: .round)
            for wire in wires {
                let hot = wire.colour == DrawnWire.hot && self.style != .monochrome
                let rgb = self.style == .monochrome ? Screen.monoRGB
                    : Screen.colour(patternEven: wire.patternEven, patternOdd: wire.patternOdd) ?? Screen.whiteRGB
                let colour = hot ? ChipColours.on : Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
                // The palette bit (orange, blue) shows a wire half a dot to
                // the right, as its pins; the hot wire too (its ends on the
                // blue pins' dots).
                let shift: CGFloat = hot || wire.patternEven & 0x80 != 0 ? 0.25 : 0
                // Through the pins: y up, on the edge between screen lines
                // 190 - y and 191 - y.
                var points = wire.points.map {
                    CGPoint(x: CGFloat($0.x) + 0.5 + shift, y: CGFloat(HiresScreen.height - 1 - $0.y))
                }
                // Out of a chip's pin, one line high: the run at its y in
                // the middle of line 191 - y.
                if points.count >= 2 {
                    let n = points.count
                    if wire.fromChip && points[1].y == points[0].y { points[0].y += 0.5; points[1].y += 0.5 }
                    if wire.toChip && points[n - 2].y == points[n - 1].y && !(n == 2 && wire.fromChip) {
                        points[n - 1].y += 0.5; points[n - 2].y += 0.5
                    }
                }
                // An end out of a pin to the left stops at the pin's dot, as
                // one to the right starts past it (the square cap reaches
                // a dot over the end).
                // Out of a chip's pin a dot further, past its outer (light
                // blue) dot.
                if points.count >= 2 {
                    func out(_ d: PinDirection, chip: Bool) -> CGFloat {
                        (d == .left ? -0.5 : 0) + (chip ? 0.5 * CGFloat(d.step.dx) : 0)
                    }
                    points[0].x += out(wire.from, chip: wire.fromChip)
                    points[points.count - 1].x += out(wire.to, chip: wire.toChip)
                }
                context.stroke(Self.path(points), with: .color(colour), style: style)
            }
        }
    }

    /// The path through `points`, each corner a quarter circle in dots
    /// (`radius`), at most half the shorter of its segments.
    private static func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 { path.addLine(to: first) }
        let k: CGFloat = 0.5523
        for i in points.indices.dropFirst() {
            guard i < points.count - 1 else { path.addLine(to: points[i]); break }
            let a = points[i - 1], c = points[i], b = points[i + 1]
            // How far back along each segment the curve starts, in its own axis.
            func back(_ from: CGPoint) -> CGPoint {
                let dx = from.x - c.x, dy = from.y - c.y
                let r = dx != 0 ? min(radius.width, abs(dx) / 2) : min(radius.height, abs(dy) / 2)
                let length = max(abs(dx), abs(dy))
                return length == 0 ? c : CGPoint(x: c.x + dx / length * r, y: c.y + dy / length * r)
            }
            let p = back(a), q = back(b)
            path.addLine(to: p)
            path.addCurve(to: q, control1: CGPoint(x: p.x + (c.x - p.x) * k, y: p.y + (c.y - p.y) * k),
                          control2: CGPoint(x: q.x + (c.x - q.x) * k, y: q.y + (c.y - q.y) * k))
        }
        return path
    }
}

/// `NativeLayer`'s texts, equatable on them and the style: the
/// Canvas draws again only when they change.
private struct TextLayer: View, Equatable {
    let texts: [DrawnText]
    let style: Screen.Style

    private var mono: Bool { style == .monochrome }

    var body: some View {
        Canvas { context, size in
            let scale = CGSize(width: size.width / CGFloat(HiresScreen.width), height: size.height / CGFloat(HiresScreen.height))
            for (text, characters) in zip(texts, DrawnText.characters(texts)) {
                draw(text, characters, in: context, scale: scale)
            }
        }
    }

    private func colour(_ rgb: Screen.RGB) -> Color {
        Color(red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255)
    }

    private static let arrowSigns: Set<String> = ["←", "→", "↑", "↓", DrawnText.shaft]

    private func draw(_ text: DrawnText, _ characters: [String?], in context: GraphicsContext, scale: CGSize) {
        let font = NativeLayer.font
        let cell = CGFloat(text.cellWidth) * scale.width, cap = CGFloat(text.capHeight) * scale.height
        let letterFont = Font(font.font(size: font.size(cap: cap, width: cell)) as CTFont)
        let arrows = font.arrows, arrowSize = arrows.size(cap: cap, width: cell)
        let arrowFont = Font(arrows.font(size: arrowSize) as CTFont), drop = arrows.arrowDrop * arrowSize
        let rgb = mono ? Screen.monoRGB
            : text.big ? Screen.colour(patternEven: text.patternEven, patternOdd: text.patternOdd) ?? .init(r: 0, g: 0, b: 0)
            : Screen.whiteRGB
        let colour = colour(rgb)
        // Big text's palette bit (every byte it draws) shows it half a pixel to the right.
        let shift: CGFloat = text.big && text.patternEven & 0x80 != 0 ? 0.5 : 0
        var resolved: [String: (text: GraphicsContext.ResolvedText, size: CGSize, baseline: CGFloat)] = [:]
        for (letter, s) in zip(text.letters, characters) {
            guard let s else { continue }
            let r = resolved[s] ?? {
                let font = TextLayer.arrowSigns.contains(s) ? arrowFont : letterFont
                let t = context.resolve(Text(s).font(font).foregroundStyle(colour))
                let m = t.measure(in: CGSize(width: 10_000, height: 10_000))
                return (t, m, t.firstBaseline(in: m))
            }()
            resolved[s] = r
            let centre = (CGFloat(letter.x) + CGFloat(text.cellWidth) / 2 + shift) * scale.width
            var baseline = CGFloat(HiresScreen.height - letter.y - text.descent) * scale.height
            if s == "←" || s == "→" { baseline += drop }
            var c = context
            c.translateBy(x: centre, y: baseline - r.baseline)
            // A shaft fills its cell and a little more, so the cells join.
            if s == DrawnText.shaft, r.size.width > 0 { c.scaleBy(x: cell * 1.1 / r.size.width, y: 1) }
            c.draw(r.text, in: CGRect(x: -r.size.width / 2, y: 0, width: r.size.width, height: r.size.height))
        }
    }
}
