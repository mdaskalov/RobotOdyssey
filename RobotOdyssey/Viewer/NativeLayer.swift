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

/// What the canvas draws of a page's layers 3 and 4 (`PageLayers`): the
/// natives' texts, and their page (the sprites and the robots) as an image
/// made once per frame, as the Apple shows it in the screen's style: colour
/// fringes, gaps and the half-pixel shift as the Apple's (green on the
/// monochrome screen), every black dot transparent (Apple2Kit's
/// `Screen.overlay`).
struct NativeDrawing: Equatable {
    let texts: [DrawnText]
    /// Layer 4's lines with anything on them, as an image, and which lines they are.
    let page: (image: CGImage, lines: Range<Int>)?

    static let empty = NativeDrawing(texts: [], page: nil)

    var isEmpty: Bool { texts.isEmpty && page == nil }

    init(texts: [DrawnText], page: (image: CGImage, lines: Range<Int>)?) {
        self.texts = texts
        self.page = page
    }

    /// `frame`'s layers 3 and 4 as the canvas shows them in `style`.
    init(_ frame: PageFrame, style: Screen.Style) {
        texts = frame.texts
        page = frame.natives.flatMap { n in Screen.overlay(n.screen, lines: n.lines, style: style).map { ($0, n.lines) } }
    }

    static func == (a: NativeDrawing, b: NativeDrawing) -> Bool {
        a.texts == b.texts && a.page?.image === b.page?.image && a.page?.lines == b.page?.lines
    }
}

/// Layers 3 and 4 of a page (`NativeDrawing`), drawn by the Mac over layer 2
/// (the shadow of the page: the Apple's pixels without the natives'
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
/// * Over them the **native page**: the sprites (DRAW_SPRITE) and the
///   robots (DRAW_ROBOTS, DRAW_ROBOT_INTERIOR) as the natives drew them on
///   the native RAM, black transparent.
///
/// The texts are a view of their own (`TextLayer`), redrawn only when they
/// change; the native page, which changes tick by tick, is an image the
/// GPU scales, as layer 2's: not drawn into a Canvas the size of the window
/// (a CPU bitmap, all of it drawn again with every new page).
struct NativeLayer: View {
    /// The texts' font.
    static let font = TextFont.sfMonoMedium

    let natives: NativeDrawing
    let style: Screen.Style
    /// The canvas's size.
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !natives.texts.isEmpty {
                TextLayer(texts: natives.texts, style: style)
                    .equatable()
                    .frame(width: size.width, height: size.height)
            }
            if let page = natives.page {
                let lineHeight = size.height / CGFloat(HiresScreen.height)
                Image(decorative: page.image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: size.width, height: CGFloat(page.lines.count) * lineHeight)
                    .offset(y: CGFloat(page.lines.lowerBound) * lineHeight)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// `NativeLayer`'s texts (layer 3), equatable on them and the style: the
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
