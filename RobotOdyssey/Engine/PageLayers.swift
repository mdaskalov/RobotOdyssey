import Apple2Kit
import Foundation

/// The canvas's layers of the two hi-res pages (Frontends.md "The native
/// layer"), kept by the machine while a world or the loader runs
/// (`Machine.layers`):
///
/// 1. the page in memory, as the game drew it: byte for byte the original's;
/// 2. the shadow of the page (Apple2Kit's `Apple2Machine.shadow`): the page
///    as the 6502 code drew it, byte for byte, but for the natives' drawings;
/// 3. the texts the natives drew (`texts`), drawn by the Mac in a modern
///    font over layer 2;
/// 4. the native page: the page of the native RAM (`ram`), where the
///    sprites and the robots are drawn as the code draws them on the page
///    in memory, on black (transparent on the canvas), over layer 3.
///
/// The native RAM is 64K laid out as main memory: its hi-res pages are the
/// natives' own, the rest a copy of main memory as it was when a native last
/// ran on it (`withRAM`): a port of the engine's code (`RobotDrawing`) runs
/// on it as the code runs on memory.
///
/// A page's layers 3 and 4 are emptied where its drawing starts
/// (DRAW_ROOM_TILES draws all of it; the loader's CLEAR_SCREEN clears page 1).
///
/// The loader's texts own their cells (`textsOwnCells`): CHAR_OUT writes a
/// letter's whole cell (7 × 8), where the game's DRAW_TEXT ORs its letters
/// into the page.  A letter clears its cell on layer 2 and takes the place
/// of the letter in it before; as soon as the code writes into its cell (a
/// space over it, the input's cursor, a clear, a picture) it is gone from
/// layer 3, its cell on layer 2 as memory has it: the Apple's pixels.
nonisolated final class PageLayers {
    /// Layer 3 of page 1 and page 2, in the order drawn.
    private(set) var texts: [[DrawnText]] = [[], []]
    /// The native RAM (64K); its pages are layer 4.
    private(set) var ram = [UInt8](repeating: 0, count: 0x10000)
    /// Whether anything was drawn on a page's layer 4 since it was emptied.
    private var drawn = [false, false]
    /// A normal text's letters own their cells (the loader's), not only
    /// their pixels (the game's).
    let textsOwnCells: Bool
    /// With `textsOwnCells`: the cells of the letters on layer 3, by the
    /// offsets of their bytes in the page.
    private var letterCells: [[Int: Int]] = [[:], [:]]

    init(textsOwnCells: Bool = false) {
        self.textsOwnCells = textsOwnCells
    }

    func copy() -> PageLayers {
        let c = PageLayers(textsOwnCells: textsOwnCells)
        c.texts = texts
        c.ram = ram                 // shared till either writes
        c.drawn = drawn
        c.letterCells = letterCells
        return c
    }

    static let pageSize = 0x2000

    /// The page (0 or 1) whose bytes the line high byte `high` is in.
    static func page(lineHigh high: UInt8) -> Int { high >= 0x40 ? 1 : 0 }

    /// A text on `page`'s layer 3.
    func add(_ text: DrawnText, page: Int) {
        texts[page].append(text)
    }

    /// `page`'s drawing starts again: its layers 3 and 4 empty.
    func clear(page: Int) {
        texts[page] = []
        letterCells[page] = [:]
        if drawn[page] {
            let base = 0x2000 + page * PageLayers.pageSize
            ram.withUnsafeMutableBufferPointer { $0.baseAddress!.advanced(by: base).update(repeating: 0, count: PageLayers.pageSize) }
            drawn[page] = false
        }
    }

    // MARK: the native RAM

    /// Runs `body` on the native RAM, its pages the natives', the rest main
    /// memory `memory` (64K) as it is now.  It may draw on either page.
    func withRAM(memory: [UInt8], _ body: (UnsafeMutablePointer<UInt8>) -> Void) {
        ram.withUnsafeMutableBufferPointer { r in
            memory.withUnsafeBufferPointer { m in
                let r = r.baseAddress!, m = m.baseAddress!
                r.update(from: m, count: 0x2000)
                (r + 0x6000).update(from: m + 0x6000, count: 0xA000)
                body(r)
            }
        }
        drawn = [true, true]
    }

    /// The sprite DRAW_SPRITE is about to draw, as `mem` (main memory) has
    /// its parameters, drawn on `page`'s layer 4 as DRAW_SPRITE draws it on
    /// the page: each set bit's two pixels from PATTERN_EVEN/ODD by the
    /// byte's column (their unset pattern bits black), the palette bit of
    /// every byte it touches the pattern's, and, at a byte boundary, the
    /// palette bit of the empty byte after its row.  False where it draws
    /// nothing (x ≥ $86, y ≥ $B1).
    func drawSprite(_ mem: [UInt8], page: Int) -> Bool {
        let x = Int(mem[\.drawX]), y = Int(mem[\.drawY])
        guard x < 0x86, y < 0xB1 else { return false }
        let rows = mem[\.spritePointer], patternEven = mem[\.patternEven], patternOdd = mem[\.patternOdd]
        let first = 2 * x / 7, shift = 2 * x % 7, span = shift == 0 ? 2 : 3
        let base = 0x2000 + page * PageLayers.pageSize
        ram.withUnsafeMutableBufferPointer { ram in
            let ram = ram.baseAddress!
            for r in 0 ..< 16 {
                let bits = mem[(rows + r) & 0xFFFF]
                let line = HiresScreen.height - 1 - (y + r)
                guard bits != 0, line >= 0 else { continue }
                let start = ram + base + HiresScreen.lineOffset[line]
                // The pixels it covers from the first byte's bit 0, 7 a byte.
                var pixels: UInt32 = 0
                for i in 0 ..< 7 where bits & (0x40 >> i) != 0 { pixels |= 3 << (shift + 2 * i) }
                for k in 0 ..< span where first + k < HiresScreen.bytesPerLine {
                    let m = 0x80 | UInt8(truncatingIfNeeded: pixels >> (7 * k)) & 0x7F
                    let pattern = (first + k) & 1 == 0 ? patternEven : patternOdd
                    start[first + k] = start[first + k] & ~m | m & pattern
                }
                if shift == 0, first + 2 < HiresScreen.bytesPerLine, start[first + 2] == 0 {
                    start[first + 2] = 0x80 & patternEven
                }
            }
        }
        drawn[page] = true
        return true
    }

    /// `page`'s layer 4 (nil: nothing drawn on it) and the lines with
    /// anything on them (top line first).
    func nativePage(_ page: Int) -> NativePage? {
        guard drawn[page] else { return nil }
        let screen = HiresScreen(ram, base: 0x2000 + page * PageLayers.pageSize)
        var top = HiresScreen.height, bottom = 0
        screen.bytes.withUnsafeBufferPointer { bytes in
            for line in 0 ..< HiresScreen.height {
                let row = UnsafeBufferPointer(rebasing: bytes[line * HiresScreen.bytesPerLine ..< (line + 1) * HiresScreen.bytesPerLine])
                if row.contains(where: { $0 != 0 }) {
                    top = min(top, line)
                    bottom = line + 1
                }
            }
        }
        return top < bottom ? NativePage(screen: screen, lines: top ..< bottom) : nil
    }

    // MARK: texts that own their cells

    /// The loader's `letter` drawn on `page`, over its cell: the letter
    /// there before is gone; the offsets in the page of the cell's bytes,
    /// to clear on layer 2.
    func add(letter: DrawnText.Letter, page: Int) -> [Int] {
        let key = PageLayers.cellKey(x: letter.x, y: letter.y)
        removeLetters(cell: key, page: page)
        let offsets = PageLayers.offsets(cell: key)
        for offset in offsets { letterCells[page][offset] = key }
        texts[page].append(DrawnText(letters: [letter]))
        return offsets
    }

    /// The code wrote to `page` at `offset` (layer 2): a letter whose cell
    /// that is in is gone; the offsets of its cell's bytes, to take from
    /// memory onto layer 2 (empty: no letter there).
    func written(page: Int, offset: Int) -> [Int] {
        guard textsOwnCells, let key = letterCells[page][offset] else { return [] }
        removeLetters(cell: key, page: page)
        let offsets = PageLayers.offsets(cell: key)
        for o in offsets { letterCells[page][o] = nil }
        return offsets
    }

    /// A letter's cell as a key: its lower left corner (`DrawnText.Letter`).
    private static func cellKey(x: Int, y: Int) -> Int { y << 16 | x }

    /// The offsets in a page of the bytes of the cell `key`: a byte column
    /// on 8 lines, its top line first.  None off the screen.
    private static func offsets(cell key: Int) -> [Int] {
        let x = key & 0xFFFF, y = key >> 16
        let column = x / 7, top = HiresScreen.height - 1 - y - 7
        guard column < HiresScreen.bytesPerLine, top >= 0, y >= 0 else { return [] }
        return (0 ..< 8).map { HiresScreen.lineOffset[top + $0] + column }
    }

    /// Takes the letters in the cell `key` off layer 3 (a text left without
    /// letters with them).
    private func removeLetters(cell key: Int, page: Int) {
        let x = key & 0xFFFF, y = key >> 16
        texts[page] = texts[page].compactMap { text in
            guard !text.big, text.letters.contains(where: { $0.x == x && $0.y == y }) else { return text }
            let rest = text.letters.filter { $0.x != x || $0.y != y }
            return rest.isEmpty ? nil : DrawnText(letters: rest)
        }
    }
}

/// A page's layer 4 (`PageLayers.nativePage`): the native page as a
/// screen, and the lines with anything on them.
nonisolated struct NativePage: Equatable {
    let screen: HiresScreen
    let lines: Range<Int>
}

/// A page as the canvas shows it: as the game drew it (layer 1, `page`), its
/// shadow (layer 2), the natives' texts (layer 3) and their page (layer 4).
/// Without layers the shadow is the page.
nonisolated struct PageFrame {
    let page, shadow: HiresScreen
    let texts: [DrawnText]
    let natives: NativePage?

    init(page: HiresScreen, shadow: HiresScreen? = nil, texts: [DrawnText] = [], natives: NativePage? = nil) {
        self.page = page
        self.shadow = shadow ?? page
        self.texts = texts
        self.natives = natives
    }

    /// The natives drew on it.
    var hasNatives: Bool { !texts.isEmpty || natives != nil }
}
