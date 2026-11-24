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
/// DRAW_SPRITE's, the robots' sprites) run as its code.
nonisolated struct Native {
    /// The routine's .sym name: the native's, and its switch's.
    let name: String
    /// The routine in the engine's map: where it starts, and its code.
    let routine: Routine
    /// The routines whose code its `item` reproduces besides its own (the
    /// robots': the drawing routines they call): it is left out where one
    /// differs.
    var uses: [Routine] = []
    /// What it draws, from the machine at its entry; nil: nothing there
    /// (off the screen; DRAW_TEXT's big text, which DRAW_BIG_TEXT draws):
    /// the code runs as ever.
    let item: (CPU6502) -> LayerItem?

    /// Where the routine starts.
    var entry: UInt16 { UInt16(routine.address) }

    /// The natives of a world of `variant`: engine main's, then its engine's.
    static func all(_ variant: Variant) -> [Native] {
        main + (robots[variant] ?? [])
    }

    /// Engine main's natives: the same in every world and version.
    private static let main: [Native] = {
        func native(_ routine: RoutineSymbol, _ item: @escaping (CPU6502) -> LayerItem?) -> Native {
            Native(name: GameSymbols.name(of: routine), routine: GameSymbols.common[keyPath: routine], item: item)
        }
        return [
            native(\.drawText) { cpu in cpu.mem[\.currentTextStyle] == 2 ? nil : .text(DrawnText(cpu.mem)) },
            native(\.drawBigText) { cpu in .text(DrawnText(cpu.mem)) },
            native(\.drawSprite) { cpu in LayerSprite(cpu.mem).map(LayerItem.sprite) },
        ]
    }()

    /// The robot drawing's natives (`RobotDrawing`) of each engine and version, by its map.
    private static let robots: [Variant: [Native]] = Dictionary(uniqueKeysWithValues: Variant.all.map { variant in
        switch variant.symbols {
        case let map as LevelsSymbols: (variant, robotNatives(map))
        case let map as KitSymbols: (variant, robotNatives(map))
        case let map as LabSymbols: (variant, robotNatives(map))
        default: (variant, [])
        }
    })

    /// DRAW_ROBOTS and DRAW_ROBOT_INTERIOR by `map`: what the port draws.
    private static func robotNatives<Map: EngineSymbols>(_ map: Map) -> [Native] {
        let graphics: [KeyPath<GameSymbols, Routine>] = [\.drawSpriteColour, \.drawSprite, \.plot, \.horizontalLine,
                                                         \.verticalLine, \.clampX, \.clampY, \.drawBox]
        let uses = graphics.map { GameSymbols.common[keyPath: $0] }
        func native(_ routine: KeyPath<Map, Routine>, _ draw: @escaping (RobotDrawing<Map>) -> Void) -> Native {
            Native(name: map.name(of: routine), routine: map[keyPath: routine], uses: uses) { cpu in
                RobotDrawing.item(cpu.mem, map, draw)
            }
        }
        return [
            native(\.drawRobots) { $0.drawRobots() },
            native(\.drawRobotInterior) { $0.drawRobotInterior() },
        ]
    }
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
        let all = Native.all(variant)
        func differs(_ n: Native) -> Bool { ([n.routine] + n.uses).contains { $0.matches(mem) == false } }
        natives = all.filter { !differs($0) }
        differing = all.filter(differs).map(\.name).sorted()
    }
}
