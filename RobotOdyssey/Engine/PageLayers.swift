import Apple2Kit
import Foundation

/// The canvas's layers of the two hi-res pages (Frontends.md "The native
/// layer"), kept by the machine while a world or the loader runs
/// (`Machine.layers`).  The page in memory is the one the game drew, one
/// byte an address; Apple2Kit gives each byte the layer that wrote it
/// (`DrawTarget`, `HiresScreen.layers`):
///
/// * layer 0: the 6502 code's own drawing;
/// * layer 1 (`textLayer`, hidden): the texts as the original code draws them
///   (DRAW_TEXT): in memory as on the Apple, but the Mac draws them
///   (`texts`, in a modern font);
/// * layer 2 (`wires`, see-through): the wires as the original code draws them
///   (DRAW_WIRES, DRAW_SOLDER_WIRE, L-shaped): in memory as on the Apple,
///   but the Mac draws them (`wires`, each out of its pins, `DrawnWire`);
/// * layer 3 (`sprites`): the sprites and the robots as the original code
///   draws them (DRAW_SPRITE_COLOUR, DRAW_ROBOTS): over the wires (the
///   Apple draws the wires over the player).
///
/// The canvas shows layers 0-2, over them the texts, then the wires, over
/// them layer 3 (`Screen.images`, groups `shown`).  The texts' dots are
/// hidden (`Apple2Machine.hiddenLayers`, `macDrawn`): black on the page.
/// The wires' layer is see-through (`Apple2Machine.seeThroughLayers`): each
/// dot a wire's code lights or clears is shown as it was before, so an
/// object or tile it crosses stays whole.  A sprite drawn over a
/// byte owns only the dots its code clears or sets: those it passes through
/// as they were (its mask lets them through, `Apple2Machine.passedDots`),
/// the text's and the room's, are transparent in layer 2, the Mac's text
/// showing there; where its code clears or sets them, its pixels cover the
/// text, as on the Apple.
///
/// A page's texts are emptied, its bytes layer 0's, where its drawing
/// starts (DRAW_ROOM_TILES draws all of it; the loader's CLEAR_SCREEN
/// clears page 1).
///
/// The loader's texts own their cells (`textsOwnCells`): CHAR_OUT writes a
/// letter's whole cell (7 × 8), where the game's DRAW_TEXT ORs its letters
/// into the page.  A letter's cell is black in memory (its bytes kept) and
/// the letter takes the place of the letter in it before; as soon as the
/// code writes into its cell (a space over it, the input's cursor, a clear,
/// a picture) it is gone from the texts, its cell's bytes back in memory: the
/// Apple's pixels.
nonisolated final class PageLayers {
    /// The texts' layer, hidden: the Mac draws them.
    static let textLayer: UInt8 = 1
    /// The wires' layer, hidden: the Mac draws them.
    static let wires: UInt8 = 2
    /// The sprites' and robots' layer.
    static let sprites: UInt8 = 3
    /// The layers whose drawing the Mac does: hidden on the page.
    static let macDrawn: Set<UInt8> = [textLayer, wires]
    /// The layers the canvas shows, in groups: the page (the texts' and
    /// the wires' dots hidden) under the texts and the wires, the sprites
    /// and robots over them.
    static let shown = [0 ... Int(wires), Int(sprites) ... Int(sprites)]
    /// The layers, bottom up, with their names (the sidebar's *Layers*).
    static let all: [(layer: UInt8, name: String)] = [(0, "Page"), (textLayer, "Texts"), (wires, "Wires"), (sprites, "Sprites")]

    /// What draws on `layer`, in a few words.
    static func contents(_ layer: UInt8) -> String {
        switch layer {
        case 0: "the 6502 code"
        case textLayer: "in the Mac's font"
        case wires: "out of their pins"
        case sprites: "sprites, robots"
        default: ""
        }
    }

    /// `screen` without the layers in `hidden`, to see what the others hold
    /// (the sidebar's eye buttons): a byte of a hidden layer keeps only the
    /// dots its code passed through (the layers' under it); layer 0
    /// hidden, its bytes are black, and so are the dots the others passed
    /// through over them, and the room's dots in a text's bytes.  The
    /// texts' and the wires' own dots are hidden anyway: their layer
    /// hidden, its bytes stay (the room's dots in them), the Mac's texts or
    /// wires go (`ViewerModel.hiddenLayers`).
    static func screen(_ screen: HiresScreen, hiding hidden: Set<UInt8>) -> HiresScreen {
        guard !hidden.isEmpty else { return screen }
        var s = screen
        let page = hidden.contains(0)
        for i in s.bytes.indices {
            let layer = s.layers[i]
            if layer == 0 {
                if page { s.bytes[i] = 0; s.restored[i] = 0 }
                continue
            }
            if hidden.contains(layer) && !macDrawn.contains(layer) {
                s.bytes[i] &= s.passed[i] | 0x80
                s.restored[i] &= s.passed[i]
                s.layers[i] = 0
                s.passed[i] = 0
            }
            if page {
                s.restored[i] = 0           // what the wires crossed: the page's
                // Left: a shown layer's own dots, and the hidden ones (black).
                s.bytes[i] &= macDrawn.contains(s.layers[i]) || s.layers[i] == 0 ? s.hidden[i] | 0x80 : ~s.passed[i]
            }
        }
        return s
    }

    /// The texts of page 1 and page 2, in the order drawn.
    private(set) var texts: [[DrawnText]] = [[], []]
    /// The wires of page 1 and page 2, in the order drawn, and the same
    /// routed together (`DrawnWire.routed`), once asked for.
    private var wires: [[DrawnWire]] = [[], []]
    private var routedWires: [[DrawnWire]?] = [nil, nil]
    /// A normal text's letters own their cells (the loader's), not only
    /// their pixels (the game's).
    let textsOwnCells: Bool
    /// With `textsOwnCells`: the cells of the letters among the texts, by the
    /// offsets of their bytes in the page, and those bytes as the code drew
    /// them.
    private var letterCells: [[Int: Int]] = [[:], [:]]
    private var cellBytes: [[Int: UInt8]] = [[:], [:]]

    init(textsOwnCells: Bool = false) {
        self.textsOwnCells = textsOwnCells
    }

    func copy() -> PageLayers {
        let c = PageLayers(textsOwnCells: textsOwnCells)
        c.texts = texts
        c.wires = wires
        c.routedWires = routedWires
        c.letterCells = letterCells
        c.cellBytes = cellBytes
        return c
    }

    static let pageSize = 0x2000

    /// The page (0 or 1) whose bytes the line high byte `high` is in.
    static func page(lineHigh high: UInt8) -> Int { high >= 0x40 ? 1 : 0 }

    /// A text on `page`.
    func add(_ text: DrawnText, page: Int) {
        texts[page].append(text)
    }

    /// A wire on `page`.
    func add(_ wire: DrawnWire, page: Int) {
        wires[page].append(wire)
        routedWires[page] = nil
    }

    /// `page`'s wires in the order drawn, each routed clear of the others.
    func wires(page: Int) -> [DrawnWire] {
        if let routed = routedWires[page] { return routed }
        let routed = DrawnWire.routed(wires[page])
        routedWires[page] = routed
        return routed
    }

    /// `page`'s drawing starts again: its texts and wires gone (the machine
    /// empties its layers, `Machine.clearLayers`).
    func clear(page: Int) {
        texts[page] = []
        wires[page] = []
        routedWires[page] = nil
        letterCells[page] = [:]
        cellBytes[page] = [:]
    }

    // MARK: texts that own their cells

    /// The loader's `letter` drawn on `page`, over its cell: the letter
    /// there before is gone.  `cell` holds the cell's bytes as the code drew
    /// them, by their offsets in the page (kept for `written`); returns the
    /// offsets, to clear in memory.
    func add(letter: DrawnText.Letter, page: Int, cell: (Int) -> UInt8) -> [Int] {
        let key = PageLayers.cellKey(x: letter.x, y: letter.y)
        removeLetters(cell: key, page: page)
        let offsets = PageLayers.offsets(cell: key)
        for offset in offsets {
            letterCells[page][offset] = key
            cellBytes[page][offset] = cell(offset)
        }
        texts[page].append(DrawnText(letters: [letter]))
        return offsets
    }

    /// The code wrote to `page` at `offset` (in memory): a letter whose cell
    /// that is in is gone; its cell's other bytes as the code drew them, to
    /// put back in memory (empty: no letter there).
    func written(page: Int, offset: Int) -> [(offset: Int, byte: UInt8)] {
        guard textsOwnCells, let key = letterCells[page][offset] else { return [] }
        removeLetters(cell: key, page: page)
        let offsets = PageLayers.offsets(cell: key)
        defer {
            for o in offsets {
                letterCells[page][o] = nil
                cellBytes[page][o] = nil
            }
        }
        return offsets.compactMap { o in o == offset ? nil : cellBytes[page][o].map { (o, $0) } }
    }

    /// The bytes of the letters' cells on `page`, as the code drew them, by
    /// their offsets in the page.
    func letterCellBytes(page: Int) -> [Int: UInt8] { cellBytes[page] }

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

    /// Takes the letters in the cell `key` off the texts (a text left without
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

/// A page as the canvas shows it: the page in memory, its bytes' layers
/// (`PageLayers`), and the natives' texts and wires.
nonisolated struct PageFrame {
    let screen: HiresScreen
    let texts: [DrawnText]
    let wires: [DrawnWire]

    init(screen: HiresScreen, texts: [DrawnText] = [], wires: [DrawnWire] = []) {
        self.screen = screen
        self.texts = texts
        self.wires = wires
    }

    /// The natives drew on it.
    var hasNatives: Bool { !texts.isEmpty || !wires.isEmpty || screen.hasLayers }
}
