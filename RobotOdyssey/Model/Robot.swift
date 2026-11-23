import Apple2Kit
import Foundation
import MOS6502

/// The robots in the engine's order (robot 0-3, the raw value), with what
/// the robot drawing has fixed in its instructions, in every engine
/// (Docs/Robots.md).
/// The manual names the three of Robotropolis (Robot Anatomy: "Sparky,
/// Checkers, and Scanner"); the fourth, freed in Level 4, has no name in the
/// game and is named after its look here.
nonisolated enum Robot: Int, CaseIterable, CustomStringConvertible {
    /// Robot 0: its checkered window drawn in cycling colours.
    case checkers
    /// Robot 1: sparks and two dots at random places.
    case sparky
    /// Robot 2: a light running along a bar.
    case scanner
    /// Robot 3 (levels only): three nested squares pulsing inwards.
    case pulser

    var description: String {
        switch self {
        case .checkers: "Checkers"
        case .sparky: "Sparky"
        case .scanner: "Scanner"
        case .pulser: "Pulser"
        }
    }

    /// The robots of an engine: all 4 in the levels; the other worlds have no robot 3.
    static func all(_ engine: EngineBuild) -> ArraySlice<Robot> {
        allCases.prefix(engine == .levels ? 4 : 3)
    }

    /// Its body object and the room that is its interior (Docs/Robots.md).
    private var fixed: (body: UInt8, interiorRoom: UInt8) {
        switch self {
        case .checkers: (0xF0, 0x09)
        case .sparky:   (0xF2, 0x0A)
        case .scanner:  (0xF4, 0x0B)
        case .pulser:   (0x01, 0x0D)
        }
    }

    var body: UInt8 { fixed.body }
    var interiorRoom: UInt8 { fixed.interiorRoom }

    /// Bytes of each robot's state (ROBOT_STATE and the tables in it).
    static let stateSize = 0x1A
}
