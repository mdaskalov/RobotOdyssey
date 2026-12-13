import Apple2Kit
import Foundation

/// The engine of the Innovation Lab and its tutorial (side B) by name: its
/// pieces at $B8E0, $D000 and $F000, its robot state and tables in the
/// world's code at $0B00, and the paintbrush, which only the lab has.  In the
/// levels' order, name by name what `LevelsSymbols` has elsewhere.
/// With `GameSymbols`, its parent, all a world of this engine has
/// (RobotOdysseyLab.sym).  Docs/Symbols.md.
/// Version 2.0's (side B: the Innovation Lab and Chip Design): the v1.1 class's names, each address
/// carried over by `Data/ro_port20.py` (v1.1's engine code aligned with
/// v2.0's), the code fingerprints v2.0's.  Regenerate rather than edit,
/// but for the part from `// MARK: v2.0's own` on, which it keeps.
nonisolated final class Lab20Symbols: GameSymbols, ToolSymbols, @unchecked Sendable {
    let build = EngineBuild.lab
    let version = Version.v2_0

    // MARK: robots and circuits, in the world's code ($0B00-$1FFF)

    // The robot drawing's tables (Docs/Robots.md).
    let grabberDX = Table(0x149A)
    let grabberDY = Table(0x149E)
    let scanDX = Table(0x14DA)
    let sparkDX = Table(0x14E8)
    let sparkDY = Table(0x14EB)

    /// The 10 parts drawn inside a robot: sprite pointer low and high bytes, x, y.
    let partSpritesLow = Table(0x14F0)
    let partSpritesHigh = Table(0x14FA)
    let partX = Table(0x1504)
    let partY = Table(0x150E)

    /// Flame sprite pointers per thruster, for thruster values 1, 2 and 3 on:
    /// 8 bytes each, the 4 low bytes then the 4 high bytes.
    let flameSprites = Table(0x1520)
    let flameDX = Table(0x1538)
    let flameDY = Table(0x153C)
    let dotSprite = Sprite(0x6A40)
    let blankSprite = Sprite(0x6A50)

    /// Two spark patterns (robot 1).
    let sparkSprites = Sprite(0x6CC0)
    let windowSprite = Sprite(0x6C90)
    let antennaSprite = Sprite(0x6CE0)
    let signalSprite = Sprite(0x6CF0)

    /// The wires: the object at the other end, then the ends' coordinates,
    /// 256 each; loose wires from +$466 (World.wire).
    let wireTo = Table(0x0B00)
    let wireAX = Table(0x0C00)
    let wireBX = Table(0x0D00)
    let wireAY = Table(0x0E00)
    let wireBY = Table(0x0F00)

    /// Per sprite: 0 no pin, 1 and 2 a pin at (PIN_DX, PIN_DY) from the
    /// object, $FD, $FE (gates) and $F0 (chips) objects with several.
    let pinTypes = Table(0x154A, guess: true)
    let pinDX = Table(0x158A, guess: true)
    let pinDY = Table(0x15CA, guess: true)

    /// The tool in the player's hand, from TOOL_OBJECTS (TAKE_TOOL at
    /// $BE6D): $00 none, $FD the soldering pen (Docs/CopyProtection.md), $FC
    /// the remote control.
    let toolMode = Byte(0x128E, guess: true)

    /// The robots' state: 4 grabbers per robot, then $1A bytes per robot
    /// (`Robot.stateSize`) with the thrusters, bumper colours, battery and switch.
    let robotGrabbers = Table(0x129F)
    let robotState = Table(0x12AB)
    let robotThrusters = Table(0x12B7)
    let robotBumpers = Table(0x12BB)
    let robotBattery = Table(0x12C3)
    let robotSwitch = Table(0x12C4)

    /// 0 without a button, 1 on a new press, 2 once the grab code is done.
    let grabState = Byte(0x1300)

    /// The pin a wire was started at (SOLDER_WIRE; 0 none), and its PIN_TYPES entry.
    let solderPin = Byte(0x1303, guess: true)
    let solderPinType = Byte(0x1304, guess: true)

    /// Where the wire started, and the room: the player leaving it cuts the wire.
    let solderX = Byte(0x1309, guess: true)
    let solderY = Byte(0x130A, guess: true)
    let solderRoom = Byte(0x130B, guess: true)

    // The robot drawing's variables: the robot being drawn and its parts.
    let drawnGrabbers = Table(0x1358)
    let partIndex = Byte(0x13A8)

    /// This tick's move, kept by KEEP_MOVE.
    let keptDX = Byte(0x13A9)
    let keptDY = Byte(0x13AA)
    let antennaSignal = Byte(0x1368)
    let antennaColour = Byte(0x1369)
    let scanPosition = Byte(0x136A)
    let sparkToggle = Byte(0x136B)
    let rainbowColour = Byte(0x136C)
    let rainbowStep = Byte(0x136D)
    let rainbowX = Byte(0x136E)
    let rainbowBit = Byte(0x136F)
    let rainbowRow = Byte(0x1370)
    let rainbowBits = Byte(0x1371)
    let randomModulus = Byte(0x1372)
    let partsLoop = Byte(0x1373)
    let drawnBumpers = Table(0x1383)
    let drawnThrusters = Table(0x1387)
    let drawnSwitch = Byte(0x138F)
    let robotX = Byte(0x1390)
    let robotY = Byte(0x1391)

    /// A sprite the battery gauge's bar is built in.
    let batteryBar = Table(0x1396)

    /// The battery's charge, then the colour of the interior parts.
    let drawnBattery = Byte(0x13A6)

    // MARK: carrying and grabbing (in the levels the piece at $B8E0)

    /// GRAB_AND_CARRY's hook (GRAB_HOOK), every tick: the wire ends on the
    /// pins of HELD_OBJECT and of the objects that follow it (a gate's, a
    /// chip's...) move by KEPT_DX/DY, the player's move, as FOLLOW_AT moves
    /// the object by it; carried onto the room's edge (x + the move 0 or
    /// $84 on, y 0 or $AF on) or out of CARRY_ROOM, a pin's wires are cut
    /// (UNSOLDER).  With nothing held CARRY_ROOM goes to 0.  The kit's and
    /// the lab's are in their $F000 pieces.
    let carryWires = Routine(0xF0A0, guess: true)

    /// The room HELD_OBJECT was taken in (CARRY_WIRES; 0 nothing held).
    let carryRoom = Byte(0x1316, guess: true)

    /// GRAB_STATE from the buttons; the kit's and the lab's own copies
    /// (their code unchecked, so the native runs in the levels only).
    let grabButton = Routine(0x180A)

    // MARK: the lab's engine piece at $B8E0

    /// PAINTBRUSH ($BEBB, the lab's main loop calls it every tick): holding
    /// the paintbrush (TOOL_MODE $E0) in the maze rooms $0D-$14 turns
    /// WALLS_ON off, and the grab button paints the tile under the player
    /// (SET_WALL): a new press toggles it, held it paints the same value.
    let paintbrush = Routine(0xBE63)

    /// POINTER and WALL_COLUMN, WALL_ROW of the tile under the player (x+4, y+8).
    let paintbrushTile = Routine(0xBEA9)

    /// A tile on the room's edge is painted in the linked room too and stays
    /// a wall where the edge has no exit.
    let paintbrushEdges = Routine(0xBEC2)

    /// The value painted (SET_WALL's A) and WALL_ROW kept while painting the edges.
    let paintValue = Byte(0x13B1)
    let paintRow = Byte(0x13B2)

    /// WALL_COLUMN of x A (X_BYTE_TABLE / 2), 0 off the screen.
    let columnOfX = Routine(0xBF63)

    /// WALL_ROW of y A (A / 16).
    let rowOfY = Routine(0xBF7A)

    // MARK: language card bank 2 at $D000 (moved in v1.0)

    let drawRobots = Routine(0xD2AB, code: 0xD2AB ..< 0xD674, md5: "c4a8ffb7e56b294fe40694e704bf5cc1")
    let drawRobot2Scan = Routine(0xD2B5)
    let drawRobot1Sparks = Routine(0xD347)
    let sparkPosition = Routine(0xD3EC)
    let randomBelowA = Routine(0xD40B)
    let random = Routine(0xD420)
    let randomStep = Routine(0xD42B)
    let drawRobot0Rainbow = Routine(0xD439)
    let drawRobotParts = Routine(0xD4BC)
    let drawRainbow = Routine(0xD5F4)
    let drawRobotInterior = Routine(0xD674, code: 0xD674 ..< 0xD768, md5: "3572e0aa0e25fcf3b306e96ed7f874e0")
    let drawBattery = Routine(0xD6B7)
    let drawInteriorParts = Routine(0xD705)

    /// The last call before the draw phase (`DrawPhase`).
    let playerInRobot = Routine(0xDBAF)

    // MARK: language card $E000-$FFFF

    /// The soldering pen, called each tick while the player holds it and the
    /// copy protection passed (Docs/CopyProtection.md).  SOLDER_TOUCH acts on
    /// what the pen touches while no wire is started; SOLDER_WIRE starts a
    /// wire at the first touch (with the solder sound) and makes it at the
    /// second.
    let solderTouch = Routine(0x18B0, guess: true)

    /// Cuts the wire of pin SOLDER_PIN (of type SOLDER_PIN_TYPE): what a
    /// new press does on a pin with a wire, with the solder sound.
    let unsolder = Routine(0x1855, guess: true)
    let solderWire = Routine(0xF59B, guess: true)

    /// Z clear if the pen's tip (object $FE, TOUCH_ANY) touches a pin (a
    /// sprite with a PIN_TYPES entry), the tip orange (5) then, else blue
    /// (6); on a new press SOLDER_PIN is the pin and
    /// (POINT_X, POINT_Y) where it is (PIN_DX/DY, or found where the tip is
    /// on a gate or chip).
    let tipOnPin = Routine(0xF647, guess: true)

    /// The wire being made, white, from where it started to the tip + (2, 4).
    let drawSolderWire = Routine(0xFAE8, guess: true)
    /// The room's wires (WIRE_TO ≠ 0, in OBJ_COLOUR) and loose wires
    /// ($D1-$DF), each L-shaped from A to B: HORIZONTAL_LINE at A's y, then
    /// VERTICAL_LINE at B's x (Docs/WorldFormat.md, *Wires*).
    let drawWires = Routine(0xFB1E)

    // MARK: v2.0's own

    // The chips and the burner (Docs/Engine.md, *Chips*), mapped in v2.0
    // first; kept by Data/ro_port20.py when it writes the class again.  The
    // lab runs the chips with the levels' code, moved to $1BA1-$1F68 and
    // its stack to $F049.

    /// The part of the chip being run and the start of that chip
    /// (`Levels20Symbols`).
    let chipPart = Word(0x20)
    let chipBase = Word(0x22)

    /// CHIP_PART += A.
    let chipAdvance = Routine(0x1BA1)

    /// Outputs waiting on the stack for CHIP_FLUSH, the value an output list
    /// writes.
    let chipQueued = Byte(0x1BAD)
    let chipValue = Byte(0x1BAE)

    /// Runs the chip at CHIP_PART (`Levels20Symbols.chipRun`).
    let chipRun = Routine(0x1BAF)
    let chipOutputs = Routine(0x1C80)
    let chipOutputsNow = Routine(0x1CEC)
    let chipNodes = Routine(0x1D11)
    let chipFlush = Routine(0x1D92)
    let chipNested = Routine(0x1DBC)

    /// Each tick after the chips (CHIPS_EVAL's JSR at $1F46; the world's
    /// code's at $08DA): the values between the chips' pin bytes and their
    /// wires, as the levels' CHIP_PINS_UPDATE ($F44D): an input pin with no
    /// wire keeps its byte; colour → 0/1 by $1540.
    let chipPinsUpdate = Routine(0x1DF4)

    /// A chip's output pin's wire (X its CHIP_PIN_OBJECTS entry), L-shaped
    /// like DRAW_WIRES' from the pin tables' A and B in LINE_COLOUR: its
    /// one caller, CHIP_PINS_UPDATE ($1E8D), draws each output pin's wire in the
    /// current room; DRAW_WIRES draws the input pins' (their other ends').
    let drawChipWire = Routine(0x1EEE, code: 0x1EEE ..< 0x1F11, md5: "ccb2fe14130e7c20a6343258085de373")

    /// A chip's pins' wires, 8 per chip (chips are objects $E7-$EE, chip n
    /// from 8n), as DRAW_CHIP_WIRE draws them: A on the chip's pin, B the
    /// other end (LINE_X1/Y1, LINE_X2/Y2).  CARRY_WIRES moves them with the chip.
    let chipWireAY = Table(0x1082)
    let chipWireBY = Table(0x10C2)
    let chipWireAX = Table(0x1102)
    let chipWireBX = Table(0x1142)

    /// CHIPS_EVAL's chip, 7 down to 0; runs the 8 chips.
    let chipIndex = Byte(0x1F11)
    let chipsEval = Routine(0x1F12)

    /// Every chip's object ($E7-$EE) in colour 6, but the burner's while
    /// it flashes.
    let chipsColour = Routine(0x1F50)

    /// An empty chip's 11 bytes (8 pins, then 07 FF FF): what the
    /// Innovation Lab's burner leaves in a chip when the burn fails.
    let emptyChip = Table(0x1F69)

    /// The chip object in the burner's socket, 0 none.
    let burnerChip = Byte(0x1F74, guess: true)
    /// Per chip object ($E7-$EE): its first entry in CHIP_PIN_OBJECTS, 8n.
    let chipPinBase = Table(0x156A)
    /// 8 per chip, its pins in stored order (1-4, then 8-5): the object at
    /// the other end of the pin's wire, 0 none.  A chip keeps its pins'
    /// wires itself (the ends at $1082/$10C2/$1102/$1142, the other end's
    /// pin at $11C2).
    let chipPinObjects = Table(0x1182)
    // The toolbox (object $E1, room 5, the lab's piece at $B8E0): a press on
    // one of its parts makes one at the player's place and room, the next
    // free one of its kind, and takes 1 off the parts left it shows.
    /// A gate of kind A (an index of TOOLBOX_GATE_KINDS) in the first free
    /// gate (TOOLBOX_FREE_GATE): its sprite, colour and two input pins, the
    /// objects after it, which follow it; CURRENT_OBJECT the gate.  Nothing
    /// when none is free.
    let toolboxGate = Routine(0xBA1C)
    /// Y the first free gate (GATE_KINDS 0) of objects $67, $6A … $CD (three
    /// objects each), A 1; A 0 when none is.
    let toolboxFreeGate = Routine(0xBA8B)
    /// The first free flip-flop of objects $25, $27 … $37 (FLIP_FLOPS_USED;
    /// its two halves, the second following the first), CURRENT_OBJECT the
    /// first half.  Nothing when none is free.
    let toolboxFlipFlop = Routine(0xBA9F)
    /// The first free node of objects $D1-$DF (NODES_USED), CURRENT_OBJECT
    /// it.  Nothing when none is free.
    let toolboxNode = Routine(0xBAB9)
    /// The toolbox's text: the parts left (TOOLBOX_LEFT) as numbers.
    let toolboxCounts = Routine(0xBC42)
    /// A press with the part HELD_OBJECT over the toolbox (TOOLBOX_OVER),
    /// nothing wired to it (PART_UNWIRED): the part put back, free again
    /// (GATE_KINDS, FLIP_FLOPS_USED or NODES_USED 0), in room $3F
    /// (SET_OBJECT_ROOM; the objects that follow it go there with
    /// MOVE_LINKED_OBJECTS), 1 more left, nothing held, GRAB_STATE $FF.
    let toolboxReturn = Routine(0xBAD2)
    /// A 1 with object A over the toolbox (object $E1): x $05-$3E, y -$02-$37 from it.
    let toolboxOver = Routine(0xBB3B)
    /// A 0 with part Y unwired: a gate (no wire on it or its two pins), a
    /// node (none on its three) or a flip-flop's first half (none on
    /// either), RETURN_FLIP_FLOP or RETURN_NODE then 1; else A 1.
    let partUnwired = Routine(0xBB68)
    let returnFlipFlop = Byte(0x1352)
    let returnNode = Byte(0x1353)
    /// A (and X) the object whose wire goes to object A: by WIRE_TO, a
    /// node's bottom pin (NODE_BOTTOM_TO) or a chip's pin (CHIP_PIN_OBJECTS,
    /// X the chip); 0 none.
    let wiredTo = Routine(0x1A99)
    /// The flip-flops, nodes and gates left, as the toolbox shows them.
    let flipFlopsLeft = Byte(0x1290)
    let nodesLeft = Byte(0x1291)
    let gatesLeft = Byte(0x1292)
    /// Per gate kind (TOOLBOX_GATE's A, 0-7): the gate's opcode (1 AND, 2 OR,
    /// 3 XOR, 4 NOT), each twice: even, its output up and its inputs below
    /// (sprites $07, $09, $0B, $0D), odd upside down.
    let toolboxGateKinds = Table(0x1418)
    /// Per object: a gate's opcode, 0 a free gate.
    let gateKinds = Table(0x119B)
    /// Per object: 1 a flip-flop in use.
    let flipFlopsUsed = Table(0x1255)
    /// Per object: 1 a node in use.
    let nodesUsed = Table(0x119A)
    // A node (sprite $19, PIN_TYPES $FD) has three pins: its input in the
    // middle, an output at the top (WIRE_TO) and one at the bottom.
    /// Per node: the object wired into its middle pin, 0 none.
    let nodeSource = Table(0x0F57)
    /// Per node: the object its bottom pin's wire goes to (its ends at
    /// $0F75/$0F84/$0F93/$0FA2).
    let nodeBottomTo = Table(0x0F66)
    // SOLDER_WIRE's other variables: the ends of the wire being made.
    /// How many ends are an output (a node's top or bottom pin, a flip-flop's
    /// top, a chip's output pin): two refuse the wire.
    let solderOutputs = Byte(0x1305)
    /// Not 0: a node is one end.
    let solderNode = Byte(0x1306)
    /// The pin the wire started at, and its PIN_TYPES entry (SOLDER_PIN, SOLDER_PIN_TYPE are the end's).
    let solderStartPin = Byte(0x1307)
    let solderStartType = Byte(0x1308)
    /// How many ends are an input (a node's middle pin, a flip-flop's
    /// bottom, a chip's input pin): two refuse the wire.
    let solderInputs = Byte(0x130C)
    /// Not 0 while SOLDER_TOUCH cuts a wire.
    let unsoldering = Byte(0x1311)
    /// The chip's pin TIP_ON_PIN found (0-7, stored order), where the tip is.
    let tipChipPin = Byte(0xFEC5)

    /// The chips' pages (`Levels20Symbols.chipPages`).
    let chipPages = Table(0xF000)

    /// The flashes left while a chip burns, 7 down to 0 (its colour from
    /// the table at $70DC).
    let burnFlashes = Byte(0xF048)
    /// The burner's button's colour (drawn at $BE13): orange (5) while a
    /// chip burns, white (7) when the burn is over or failed.
    let burnButtonColour = Byte(0x1302)

    /// CHIP_RUN's stack of chips: its entries above the first, high and
    /// low bytes.
    let chipNestDepth = Byte(0xF049)
    let chipNestHigh = Table(0xF04A)
    let chipNestLow = Table(0xF072)
}
