import Apple2Kit
import Foundation
import MOS6502

/// The robots in the engine's order (robot 0-3, the raw value), with what the
/// robot drawing has fixed in its instructions, in every engine (Docs/Robots.md).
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

    /// Body object, interior room and the colour of its parts there; the
    /// antenna takes the colour of the antenna object and transmits when the
    /// signal object is orange.
    private var fixed: (body: UInt8, interiorRoom: UInt8, interiorColour: UInt8, antenna: UInt8, signal: UInt8) {
        switch self {
        case .checkers: (0xF0, 0x09, 7, 0x66, 0x59)
        case .sparky:   (0xF2, 0x0A, 6, 0xE6, 0xE5)
        case .scanner:  (0xF4, 0x0B, 7, 0xE3, 0xE2)
        case .pulser:   (0x01, 0x0D, 7, 0x0C, 0x0B)
        }
    }

    var body: UInt8 { fixed.body }
    var interiorRoom: UInt8 { fixed.interiorRoom }
    var interiorColour: UInt8 { fixed.interiorColour }
    var antennaObject: UInt8 { fixed.antenna }
    var signalObject: UInt8 { fixed.signal }

    /// Bytes of each robot's state (ROBOT_STATE and the tables in it).
    static let stateSize = 0x1A
    /// Where its state starts in ROBOT_STATE and the tables in it (thrusters, bumpers, battery, switch).
    var state: Int { Robot.stateSize * rawValue }
    /// Where its 4 grabbers start in ROBOT_GRABBERS.
    var grabbers: Int { 4 * rawValue }

    /// World sprites: the battery's frame and cells, the switch on and off.
    static let batteryFrame = 32, batteryCells = 30, switchOn = 48, switchOff = 49

    /// The world sprite of a grabber of value 1, 2, 3 and anything else (not 0: none).
    static func grabberSprite(_ value: UInt8, _ engine: EngineBuild) -> Int {
        (engine == .levels ? levelsGrabbers : otherGrabbers)[min(Int(value), 4) - 1]
    }
    private static let levelsGrabbers = [60, 61, 62, 59], otherGrabbers = [59, 61, 60, 58]
}
