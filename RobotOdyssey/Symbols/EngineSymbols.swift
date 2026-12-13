import Apple2Kit
import Foundation

/// What the engines share by name, each at places of its own
/// (`LevelsSymbols`, `KitSymbols`, `LabSymbols`, v2.0's and the
/// Preview's `Preview20Symbols`): the robots and the circuits, the wires,
/// the robot drawing.  Code that runs in every engine is written for these
/// names – the natives for any map that has them (`Engine`, the compiler
/// makes a version an engine), the model and the viewer for the map of the
/// world they look at (`Variant.symbols`).  What the names stand for is
/// told where the levels declare them.  The player's tools are the three
/// engines' of the game (`ToolSymbols`).
nonisolated protocol EngineSymbols: GameSymbols {
    /// The engine, and the disks' version: only the language card's $D000
    /// bank moved between v1.0 and v1.1, some routines with it.
    var build: EngineBuild { get }
    var version: Version { get }

    var grabberDX: Table { get }
    var grabberDY: Table { get }
    var scanDX: Table { get }
    var sparkDX: Table { get }
    var sparkDY: Table { get }
    var partSpritesLow: Table { get }
    var partSpritesHigh: Table { get }
    var partX: Table { get }
    var partY: Table { get }
    var flameSprites: Table { get }
    var flameDX: Table { get }
    var flameDY: Table { get }
    var dotSprite: Sprite { get }
    var blankSprite: Sprite { get }
    var sparkSprites: Sprite { get }
    var windowSprite: Sprite { get }
    var antennaSprite: Sprite { get }
    var signalSprite: Sprite { get }
    var wireTo: Table { get }
    var wireAX: Table { get }
    var wireBX: Table { get }
    var wireAY: Table { get }
    var wireBY: Table { get }
    var toolMode: Byte { get }
    var robotGrabbers: Table { get }
    var robotState: Table { get }
    var robotThrusters: Table { get }
    var robotBumpers: Table { get }
    var robotBattery: Table { get }
    var robotSwitch: Table { get }
    var grabState: Byte { get }
    var solderPin: Byte { get }
    var drawnGrabbers: Table { get }
    var partIndex: Byte { get }
    var keptDX: Byte { get }
    var keptDY: Byte { get }
    var antennaSignal: Byte { get }
    var antennaColour: Byte { get }
    var scanPosition: Byte { get }
    var sparkToggle: Byte { get }
    var rainbowColour: Byte { get }
    var rainbowStep: Byte { get }
    var rainbowX: Byte { get }
    var rainbowBit: Byte { get }
    var rainbowRow: Byte { get }
    var rainbowBits: Byte { get }
    var randomModulus: Byte { get }
    var partsLoop: Byte { get }
    var drawnBumpers: Table { get }
    var drawnThrusters: Table { get }
    var drawnSwitch: Byte { get }
    var robotX: Byte { get }
    var robotY: Byte { get }
    var batteryBar: Table { get }
    var drawnBattery: Byte { get }
    var grabButton: Routine { get }
    var drawRobots: Routine { get }
    var drawRobot2Scan: Routine { get }
    var drawRobot1Sparks: Routine { get }
    var sparkPosition: Routine { get }
    var randomBelowA: Routine { get }
    var random: Routine { get }
    var randomStep: Routine { get }
    var drawRobot0Rainbow: Routine { get }
    var drawRobotParts: Routine { get }
    var drawRainbow: Routine { get }
    var drawRobotInterior: Routine { get }
    var drawBattery: Routine { get }
    var drawInteriorParts: Routine { get }
}

/// The player's tools, in the three engines of the game (`LevelsSymbols`,
/// `KitSymbols`, `LabSymbols` and v2.0's): the soldering pen and the pins
/// it solders, carrying an object with its wires, looking out of a robot.
/// The Preview's engine has none of them (`Preview20Symbols`): its player
/// takes no tool, carries nothing wired and enters no robot.
nonisolated protocol ToolSymbols: EngineSymbols {
    var pinTypes: Table { get }
    var pinDX: Table { get }
    var pinDY: Table { get }
    var solderPinType: Byte { get }
    var solderX: Byte { get }
    var solderY: Byte { get }
    var solderRoom: Byte { get }
    var carryWires: Routine { get }
    var carryRoom: Byte { get }
    var playerInRobot: Routine { get }
    var solderTouch: Routine { get }
    var unsolder: Routine { get }
    var solderWire: Routine { get }
    var tipOnPin: Routine { get }
    var drawSolderWire: Routine { get }
    var drawWires: Routine { get }
}

/// The chips, in the engines that run them – the levels' and the lab's
/// (the kit's and the Preview's have none) – where they are mapped: so far
/// v2.0's (`Levels20Symbols`, `Lab20Symbols`).  Their programs, 8 of $400
/// bytes at the pages of `chipPages`, and their pins' directions
/// (`GameSymbols.chipPins`), as `ChipSlot` reads them (Docs/Engine.md, *Chips*),
/// and their pins' wires (`chipPinObjects` from `chipPinBase`, by object).
nonisolated protocol ChipSymbols: EngineSymbols {
    var chipPages: Table { get }
    var chipRun: Routine { get }
    var chipsEval: Routine { get }
    var chipPinsUpdate: Routine { get }
    var chipPinBase: Table { get }
    var chipPinObjects: Table { get }
}

nonisolated extension Levels20Symbols: ChipSymbols {}
nonisolated extension Lab20Symbols: ChipSymbols {}

/// The routine that draws a chip's output pin's wire, in the engines that
/// run chips (the levels' and the lab's, both versions): a copy of
/// DRAW_WIRES's wire drawing, the DRAW_WIRES native there too (`Native.also`).
nonisolated protocol ChipWireSymbols: ToolSymbols {
    var drawChipWire: Routine { get }
    var chipWireAY: Table { get }
    var chipWireBY: Table { get }
    var chipWireAX: Table { get }
    var chipWireBX: Table { get }
}

nonisolated extension LevelsSymbols: ChipWireSymbols {}
nonisolated extension LabSymbols: ChipWireSymbols {}
nonisolated extension Levels20Symbols: ChipWireSymbols {}
nonisolated extension Lab20Symbols: ChipWireSymbols {}
