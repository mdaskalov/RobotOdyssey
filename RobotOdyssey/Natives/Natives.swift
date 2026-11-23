import Apple2Kit
import Foundation
import MOS6502

/// A native routine: an engine routine whose drawing the Mac draws on the
/// native layer (`PageLayers`), at its resolution over the shadow of the
/// pages, each with a switch (`Apple2Machine.switchedOff`, by `name`).  It
/// is an Apple2Kit traced native (`Apple2Machine.addNative`,
/// `NativeFlags.ignoresGraphics`): where the 6502 code reaches its entry,
/// `item` reads what it draws from its parameters, then its original code
/// runs, memory, registers and cycles all the original's, its writes to the
/// pages kept out of the shadow, and the item goes on the native layer.
/// Switched off, the code runs as ever and draws on the shadow: the Apple's
/// pixels.  The natives the code of one calls (DRAW_BIG_TEXT's letters are
/// DRAW_SPRITE's) run as its code.
nonisolated struct Native {
    /// The routine's .sym name: the native's, and its switch's.
    let name: String
    /// The routine in the engine's map: where it starts, and its code.
    let routine: Routine
    /// What it draws, from the machine at its entry; nil: nothing there
    /// (off the screen; DRAW_TEXT's big text, which DRAW_BIG_TEXT draws):
    /// the code runs as ever.
    let item: (CPU6502) -> LayerItem?

    /// Where the routine starts.
    var entry: UInt16 { UInt16(routine.address) }

    /// The engine's natives: in engine main, the same in every world and version.
    static let all: [Native] = {
        func native(_ routine: RoutineSymbol, _ item: @escaping (CPU6502) -> LayerItem?) -> Native {
            Native(name: GameSymbols.name(of: routine), routine: GameSymbols.common[keyPath: routine], item: item)
        }
        return [
            native(\.drawText) { cpu in cpu.mem[\.currentTextStyle] == 2 ? nil : .text(DrawnText(cpu.mem)) },
            native(\.drawBigText) { cpu in .text(DrawnText(cpu.mem)) },
            native(\.drawSprite) { cpu in LayerSprite(cpu.mem).map(LayerItem.sprite) },
        ]
    }()
}

/// The loader's check of a world's engine code, made when it loads the world
/// (before any of the code runs; the worlds' start-up code changes no engine
/// code): which natives may draw for their routines, and which routines
/// differ from the version's code (a modified or damaged disk), whose
/// natives are left out (the code runs as ever).  DRAW_TEXT and
/// DRAW_BIG_TEXT change their own code and have no fingerprint.
nonisolated struct CodeCheck {
    let variant: Variant
    /// The natives whose routines have their fingerprints.
    let natives: [Native]
    /// Names of the routines whose code differs.
    let differing: [String]

    /// Checks `mem` (language card bank 2 mapped) as the code of `variant`.
    init(_ mem: [UInt8], _ variant: Variant) {
        self.variant = variant
        natives = Native.all.filter { $0.routine.matches(mem) ?? true }
        differing = Native.all.filter { $0.routine.matches(mem) == false }.map(\.name).sorted()
    }
}
