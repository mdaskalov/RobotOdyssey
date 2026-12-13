import Apple2Kit
import Foundation
import MOS6502

/// A native routine: an engine routine called (JSR) where the Mac draws on
/// the canvas's layers (`PageLayers`), each with a switch
/// (`Apple2Machine.switchedOff`, by `name`).  It is an Apple2Kit native
/// (`Apple2Machine.addNative`): its original code always runs, memory,
/// registers and cycles the original's, and draws on a layer of the page
/// or nowhere (`NativeCall.run(into:)`).
///
/// * A text (`.text`): `draw` puts it among the texts from the parameters
///   at the entry (the Mac draws it in its font); the code draws its pixels
///   on the hidden texts' layer (`PageLayers`).
/// * The sprites and the robots (`.layer`): the code draws them on the
///   page, its bytes the sprites' layer's.
/// * The wires (`.wires`, DRAW_WIRES, also at DRAW_CHIP_WIRE, and
///   DRAW_SOLDER_WIRE): the code draws
///   them on the hidden wires' layer, and each line it draws (a wire's
///   HORIZONTAL_LINE, its VERTICAL_LINE follows) puts the wire among
///   `page`'s, routed out of its pins (`DrawnWire`, `PinDirection`): the
///   Mac draws it under the sprites.
///
/// The natives the code of one calls (big text's letters are
/// DRAW_SPRITE's, the robots' sprites) draw where it draws.  DRAW_TEXT is
/// the texts' only native, big text too: it reaches DRAW_BIG_TEXT by a JMP
/// ($A2F6, A its only change), which no native sees.  DRAW_SPRITE is no
/// native: DRAW_SPRITE_COLOUR reaches it by a JMP ($9CCD), and its one JSR
/// ($A4A6) is big text's, inside DRAW_TEXT: a native there would never
/// decide where a sprite is drawn.  DRAW_SPRITE_COLOUR fires on a JMP too
/// (`onJump`): many callers draw their last sprite by `JMP
/// DRAW_SPRITE_COLOUR`.  Switched off, the code runs as ever and
/// draws on the page: the Apple's pixels.
nonisolated struct Native {
    /// What the native does with the drawing.
    enum Drawing {
        /// Puts a text among `page`'s from the machine at the entry.
        case text((_ cpu: CPU6502, _ layers: PageLayers, _ page: Int) -> Void)
        /// The code draws on the sprites' layer.
        case layer
        /// The code draws wires on the wires' layer; the Mac draws them routed.
        case wires
    }

    /// The routine's .sym name: the native's, and its switch's.
    let name: String
    /// The routine in the engine's map: where it starts, and its code.
    let routine: Routine
    let drawing: Drawing
    /// Further routines that do the same as `routine` elsewhere, the
    /// native at their entries too, under its name and switch: the engine
    /// has two copies of one drawing (DRAW_CHIP_WIRE, DRAW_WIRES's wire
    /// for a chip's output pins).  The code check keeps those whose code
    /// matches (`CodeCheck`).
    var also: [(name: String, routine: Routine)] = []
    /// Also where a JMP gets there (`Apple2Machine.addNative(onJump:)`):
    /// a caller's tail call.
    var onJump = false

    /// Where the routine starts.
    var entry: UInt16 { UInt16(routine.address) }
    /// Where it and the routines `also` start.
    var entries: [UInt16] { [entry] + also.map { UInt16($0.routine.address) } }

    /// The layer its code draws on (`PageLayers`).
    var layer: UInt8 {
        switch drawing {
        case .text: PageLayers.textLayer
        case .layer: PageLayers.sprites
        case .wires: PageLayers.wires
        }
    }

    /// The natives of a world of `variant`: engine main's, then its engine's.
    /// The Preview has none (2026-12-02): its narration windows draw over
    /// the sprites on the page, which a sprites' layer over the page would
    /// cover; it runs as the Apple does.
    static func all(_ variant: Variant) -> [Native] {
        variant.engine == .preview ? [] : main + (robots[variant] ?? [])
    }

    /// Engine main's natives: the same in every world and version.
    private static let main: [Native] = {
        func native(_ routine: RoutineSymbol, _ drawing: Drawing, onJump: Bool = false) -> Native {
            Native(name: GameSymbols.name(of: routine), routine: GameSymbols.common[keyPath: routine], drawing: drawing,
                   onJump: onJump)
        }
        return [
            native(\.drawText, .text { cpu, layers, page in layers.add(DrawnText(cpu.mem), page: page) }),
            // Its callers' last sprite is often a tail call (a sentry's head, the grab box).
            native(\.drawSpriteColour, .layer, onJump: true),
        ]
    }()

    /// The robot and wire drawing's natives of each engine and version, by its map.
    private static let robots: [Variant: [Native]] = Dictionary(uniqueKeysWithValues: Variant.all.map { variant in
        switch variant.symbols {
        case let map as LevelsSymbols: (variant, engineNatives(map, chipWire: chipWire(map)))
        case let map as KitSymbols: (variant, engineNatives(map))
        case let map as LabSymbols: (variant, engineNatives(map, chipWire: chipWire(map)))
        case let map as Levels20Symbols: (variant, engineNatives(map, chipWire: chipWire(map)))
        case let map as Kit20Symbols: (variant, engineNatives(map))
        case let map as Lab20Symbols: (variant, engineNatives(map, chipWire: chipWire(map)))
        default: (variant, [])
        }
    })

    /// DRAW_ROBOTS by `map`: its code draws on the sprites' layer, the
    /// robots' bodies and the sprites it calls.  DRAW_ROBOT_INTERIOR is no
    /// native (2026-11-26): it draws only sprites (the battery, the
    /// thrusters, the bumpers, the periscope), through DRAW_SPRITE_COLOUR.
    /// DRAW_WIRES and DRAW_SOLDER_WIRE (the wire being made) by `map`: their
    /// code draws on the wires' layer, the Mac the wires.  DRAW_WIRES is
    /// also at `chipWire`, in the engines that run chips: the chips' pin
    /// update draws a chip's output pin's wire with a copy of its wire
    /// drawing (DRAW_WIRES draws each wire from its input pin, and so not
    /// those).
    private static func engineNatives<Map: ToolSymbols>(_ map: Map, chipWire: (name: String, routine: Routine)? = nil) -> [Native] {
        [Native(name: map.name(of: \Map.drawRobots), routine: map.drawRobots, drawing: .layer),
         Native(name: map.name(of: \Map.drawWires), routine: map.drawWires, drawing: .wires, also: chipWire.map { [$0] } ?? []),
         Native(name: map.name(of: \Map.drawSolderWire), routine: map.drawSolderWire, drawing: .wires)]
    }

    /// DRAW_CHIP_WIRE by `map`: DRAW_WIRES's wire drawing for a chip's output pin.
    private static func chipWire<Map: ChipWireSymbols>(_ map: Map) -> (name: String, routine: Routine) {
        (map.name(of: \Map.drawChipWire), map.drawChipWire)
    }
}

/// The loader's check of a world's engine code, made when it loads the world
/// (before any of the code runs; the worlds' start-up code changes no engine
/// code): which natives may draw for their routines, and which routines
/// differ from the version's code (a modified or damaged disk), whose
/// natives are left out (the code runs as ever; a routine of a native's
/// `also`, only its entry).  DRAW_TEXT changes its
/// own code and has no fingerprint.
nonisolated struct CodeCheck {
    let variant: Variant
    /// The natives whose routines have their fingerprints.
    let natives: [Native]
    /// Names of the routines whose code differs.
    let differing: [String]

    /// Checks `mem` (language card bank 2 mapped) as the code of `variant`.
    init(_ mem: [UInt8], _ variant: Variant) {
        self.variant = variant
        let all = Native.all(variant)
        func differs(_ r: Routine) -> Bool { r.matches(mem) == false }
        natives = all.filter { !differs($0.routine) }.map { n in
            var n = n
            n.also = n.also.filter { !differs($0.routine) }
            return n
        }
        differing = all.flatMap { n in (differs(n.routine) ? [n.name] : []) + n.also.filter { differs($0.routine) }.map(\.name) }.sorted()
    }
}
