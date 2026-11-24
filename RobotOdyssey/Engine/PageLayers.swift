import Apple2Kit
import Foundation

/// The canvas's layers of the two hi-res pages (Frontends.md "The native
/// layer"), kept by the machine while a world or the loader runs
/// (`Machine.layers`):
///
/// 1. the page in memory, as the game drew it: byte for byte the original's;
/// 2. the shadow of the page (Apple2Kit's `Apple2Machine.shadow`): the page
///    as the 6502 code drew it, byte for byte, but for the natives' drawings;
/// 3. the native layer: those drawings as what they draw (`items`, in the
///    order drawn), drawn by the Mac at its resolution over layer 2.
///
/// A page's layer 3 is emptied where its drawing starts (DRAW_ROOM_TILES
/// draws all of it; the loader's CLEAR_SCREEN clears page 1).
///
/// The loader's texts own their cells (`textsOwnCells`): CHAR_OUT writes a
/// letter's whole cell (7 × 8), where the game's DRAW_TEXT ORs its letters
/// into the page.  A letter clears its cell on layer 2 and takes the place
/// of the letter in it before; as soon as the code writes into its cell (a
/// space over it, the input's cursor, a clear, a picture) it is gone from
/// layer 3, its cell on layer 2 as memory has it: the Apple's pixels.
nonisolated final class PageLayers {
    /// Layer 3 of page 1 and page 2.
    private(set) var items: [[LayerItem]] = [[], []]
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
        c.items = items
        c.letterCells = letterCells
        return c
    }

    static let pageSize = 0x2000

    /// The page (0 or 1) whose bytes the line high byte `high` is in.
    static func page(lineHigh high: UInt8) -> Int { high >= 0x40 ? 1 : 0 }

    /// A drawing on `page`'s layer 3.
    func add(_ item: LayerItem, page: Int) {
        items[page].append(item)
    }

    /// `page`'s drawing starts again: its layer 3 empty.
    func clear(page: Int) {
        items[page] = []
        letterCells[page] = [:]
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
        items[page].append(.text(DrawnText(letters: [letter])))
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
        items[page] = items[page].compactMap { item in
            guard case .text(let text) = item, !text.big, text.letters.contains(where: { $0.x == x && $0.y == y }) else { return item }
            let rest = text.letters.filter { $0.x != x || $0.y != y }
            return rest.isEmpty ? nil : .text(DrawnText(letters: rest))
        }
    }
}

/// A drawing on layer 3: what it draws, in the engine's coordinates.
nonisolated enum LayerItem: Equatable {
    case text(DrawnText)
    case sprite(LayerSprite)
    case bytes(LayerBytes)
}

/// A sprite DRAW_SPRITE drew: its 16 rows (row 0 at the bottom), each bit
/// two pixels across, bit 6 on the left; at (x, y), x in object units (two
/// pixels), y the bottom row's line counted from the bottom of the screen;
/// in the colour of PATTERN_EVEN/ODD (the pixels it sets in even and odd
/// byte columns, bit 7 the palette).
nonisolated struct LayerSprite: Equatable {
    let rows: [UInt8]
    let x, y: Int
    let patternEven, patternOdd: UInt8

    /// The sprite DRAW_SPRITE is about to draw, in `mem` where it starts;
    /// nil where it draws nothing (x ≥ $86, y ≥ $B1).
    init?(_ mem: [UInt8]) {
        let x = Int(mem[\.drawX]), y = Int(mem[\.drawY])
        guard x < 0x86, y < 0xB1 else { return nil }
        let rows = mem[\.spritePointer]
        self.rows = (0 ..< 16).map { mem[(rows + $0) & 0xFFFF] }
        self.x = x
        self.y = y
        patternEven = mem[\.patternEven]
        patternOdd = mem[\.patternOdd]
    }

    /// The lines (top line first) its rows with bits set are on.
    var lines: Range<Int> {
        let set = rows.indices.filter { rows[$0] != 0 }
        guard let low = set.first, let high = set.last else { return 0 ..< 0 }
        return max(0, HiresScreen.height - 1 - (y + high)) ..< max(0, HiresScreen.height - (y + low))
    }

    /// Draws it on `screen` as DRAW_SPRITE draws it on the page: each set
    /// bit's two pixels from PATTERN_EVEN/ODD by the byte's column (their
    /// unset pattern bits black), the palette bit of every byte it touches
    /// the pattern's, and, at a byte boundary, the palette bit of the empty
    /// byte after its row.
    func draw(on screen: inout HiresScreen) {
        let first = 2 * x / 7, shift = 2 * x % 7
        let span = shift == 0 ? 2 : 3
        for (r, bits) in rows.enumerated() where bits != 0 {
            let line = HiresScreen.height - 1 - (y + r)
            guard line >= 0 else { continue }
            let start = line * HiresScreen.bytesPerLine
            var masks = [UInt8](repeating: 0x80, count: span)
            for i in 0 ..< 7 where bits & (0x40 >> i) != 0 {
                for q in [shift + 2 * i, shift + 2 * i + 1] { masks[q / 7] |= 1 << (q % 7) }
            }
            for (k, m) in masks.enumerated() where first + k < HiresScreen.bytesPerLine {
                let b = start + first + k, pattern = (first + k) & 1 == 0 ? patternEven : patternOdd
                screen.bytes[b] = screen.bytes[b] & ~m | m & pattern
            }
            if shift == 0, first + 2 < HiresScreen.bytesPerLine, screen.bytes[start + first + 2] == 0 {
                screen.bytes[start + first + 2] = 0x80 & patternEven
            }
        }
    }
}

/// What a routine drew on a page as the bits it wrote (the robots,
/// `RobotDrawing`): each byte it wrote to, the bits it set or cleared there
/// and their values.  On a page of its own it is drawn over what is there,
/// as on the Apple.
nonisolated struct LayerBytes: Equatable {
    /// Each byte: its index in a `HiresScreen` (line × 40 + column) << 16,
    /// the bits written << 8, the byte.
    let bytes: [UInt32]
    /// The lines (top line first) it wrote on.
    let lines: Range<Int>

    /// The bits `mask` has set in a page's 8K (as in memory), with their
    /// values in `page` (its 8K); nil: none.
    init?(mask: [UInt8], page: ArraySlice<UInt8>) {
        var bytes: [UInt32] = [], top = HiresScreen.height, bottom = 0
        for (offset, bits) in mask.enumerated() where bits != 0 {
            let index = LayerBytes.screenIndex[offset]
            guard index >= 0 else { continue }
            let line = index / HiresScreen.bytesPerLine
            top = min(top, line)
            bottom = max(bottom, line + 1)
            bytes.append(UInt32(index) << 16 | UInt32(bits) << 8 | UInt32(page[page.startIndex + offset]))
        }
        guard !bytes.isEmpty else { return nil }
        self.bytes = bytes
        lines = top ..< bottom
    }

    /// Draws it on `screen`: its bits in place of those there.
    func draw(on screen: inout HiresScreen) {
        for b in bytes {
            let index = Int(b >> 16), bits = UInt8(truncatingIfNeeded: b >> 8), value = UInt8(truncatingIfNeeded: b)
            screen.bytes[index] = screen.bytes[index] & ~bits | value & bits
        }
    }

    /// For each offset in a page's 8K, its index in a `HiresScreen`; -1:
    /// none (the bytes between the lines).
    private static let screenIndex: [Int] = {
        var index = [Int](repeating: -1, count: PageLayers.pageSize)
        for (line, offset) in HiresScreen.lineOffset.enumerated() {
            for column in 0 ..< HiresScreen.bytesPerLine { index[offset + column] = line * HiresScreen.bytesPerLine + column }
        }
        return index
    }()
}

/// A page as the canvas shows it: as the game drew it (layer 1, `page`), its
/// shadow (layer 2) and the native layer over it (`items`).  Without layers
/// the shadow is the page.
nonisolated struct PageFrame {
    let page, shadow: HiresScreen
    let items: [LayerItem]

    init(page: HiresScreen, shadow: HiresScreen? = nil, items: [LayerItem] = []) {
        self.page = page
        self.shadow = shadow ?? page
        self.items = items
    }
}
