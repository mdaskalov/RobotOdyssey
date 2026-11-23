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
