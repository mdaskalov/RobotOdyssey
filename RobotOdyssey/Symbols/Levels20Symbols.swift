import Apple2Kit
import Foundation

/// The engine of the Robotropolis levels 1-5 (side A) by name: the levels'
/// engine pieces at $1A50, $B8E0, $D000 and $F000 and their variables in
/// the world image ($8200-$8EEF), with what only the levels have: the tools,
/// the fourth robot, the player's walk.  Sorted by address.
/// With `GameSymbols`, its parent, all a world of this engine has
/// (RobotOdyssey.sym, RobotOdyssey_v1.0.sym).  Docs/Symbols.md.
/// Version 2.0's (side A): the v1.1 class's names, each address
/// carried over by `Data/ro_port20.py` (v1.1's engine code aligned with
/// v2.0's), the code fingerprints v2.0's.  Regenerate rather than edit,
/// but for the part from `// MARK: v2.0's own` on, which it keeps.
nonisolated final class Levels20Symbols: GameSymbols, ToolSymbols, @unchecked Sendable {
    let build = EngineBuild.levels
    let version = Version.v2_0

    // MARK: the levels' engine piece at $1A50

    let keyTHandler = Routine(0x1AB0)
    let eng1AB0 = Routine(0x1B10)
    let eng1DB6 = Routine(0x1DEA)
    let formatNumbers = Routine(0x1DFE)
    let eng1E3B = Routine(0x1E58)

    // MARK: robots and circuits, in the world image ($8200-$8EEF)

    // The robot drawing's tables (Docs/Robots.md).
    let grabberDX = Table(0x82D7)
    let grabberDY = Table(0x82DB)

    /// The tools (TAKE_TOOL), 3 each: the object ($00 the player's own
    /// look, $FD the soldering pen, $FC the remote control), the key that
    /// takes it (C, S, R), and the colour and sprite of the tool's tip
    /// (object $FE, on the player: the pen's, blank for the others).
    let toolObjects = Table(0x82F7)
    let toolKeys = Table(0x82F9)
    let toolTipColours = Table(0x82FB)
    let toolTipSprites = Table(0x82FD)
    let scanDX = Table(0x8317)
    let sparkDX = Table(0x8325)
    let sparkDY = Table(0x8328)
    let pulseStart = Table(0x832D)
    let pulseColours = Table(0x8330)

    /// The 10 parts drawn inside a robot: sprite pointer low and high bytes, x, y.
    let partSpritesLow = Table(0x8339)
    let partSpritesHigh = Table(0x8343)
    let partX = Table(0x834D)
    let partY = Table(0x8357)

    /// Flame sprite pointers per thruster, for thruster values 1, 2 and 3 on:
    /// 8 bytes each, the 4 low bytes then the 4 high bytes.
    let flameSprites = Table(0x8369)
    let flameDX = Table(0x8381)
    let flameDY = Table(0x8385)
    let dotSprite = Sprite(0x84C0)
    let blankSprite = Sprite(0x84D0)

    /// Three nested squares (robot 3).
    let squareSprites = Sprite(0x84E0)

    /// Two spark patterns (robot 1).
    let sparkSprites = Sprite(0x8510)
    let windowSprite = Sprite(0x8530)
    let antennaSprite = Sprite(0x8540)
    let signalSprite = Sprite(0x8550)

    /// The wires: the object at the other end, then the ends' coordinates,
    /// 256 each; loose wires from +$466 (World.wire).
    let wireTo = Table(0x8618)
    let wireAX = Table(0x8718)
    let wireBX = Table(0x8818)
    let wireAY = Table(0x8918)
    let wireBY = Table(0x8A18)
    let pinLine = Table(0x8A7E, guess: true)

    /// Per sprite: 0 no pin, 1 and 2 a pin at (PIN_DX, PIN_DY) from the
    /// object, $FD, $FE (gates) and $F0 (chips) objects with several.
    let pinTypes = Table(0x8393, guess: true)

    /// The pin each chip's pins are wired to, 8 per chip (chips are objects
    /// $E7-$EE).
    let chipPinObjects = Table(0x8C9A, guess: true)
    let pinDX = Table(0x83D3, guess: true)
    let pinDY = Table(0x8413, guess: true)
    let gateType = Table(0x8CB3, guess: true)

    /// The tool in the player's hand, from TOOL_OBJECTS (TAKE_TOOL at
    /// $BE6D): $00 none, $FD the soldering pen (Docs/CopyProtection.md), $FC
    /// the remote control.
    let toolMode = Byte(0x8DA6, guess: true)

    /// The remote control's switch, the player's colour as its button left
    /// it (REMOTE_CONTROL): 5 (orange) the robots and the circuits run, 7
    /// (white) they stand still.
    let remoteSwitch = Byte(0x8DA7)

    /// The robots' state: 4 grabbers per robot, then $1A bytes per robot
    /// (`Robot.stateSize`) with the thrusters, bumper colours, battery and switch.
    let robotGrabbers = Table(0x8DB9)
    let robotState = Table(0x8DC9)
    let robotThrusters = Table(0x8DD5)
    let robotBumpers = Table(0x8DD9)
    let robotBattery = Table(0x8DE1)
    let robotSwitch = Table(0x8DE2)

    /// 0 without a button, 1 on a new press, 2 once the grab code is done.
    let grabState = Byte(0x8E3A)

    /// The pin a wire was started at (SOLDER_WIRE; 0 none), and its PIN_TYPES entry.
    let solderPin = Byte(0x8E3C, guess: true)
    let solderPinType = Byte(0x8E3D, guess: true)

    /// Where the wire started, and the room: the player leaving it cuts the wire.
    let solderX = Byte(0x8E42, guess: true)
    let solderY = Byte(0x8E43, guess: true)
    let solderRoom = Byte(0x8E44, guess: true)

    // The robot drawing's variables: the robot being drawn and its parts.
    let drawnGrabbers = Table(0x8E7A)
    let partIndex = Byte(0x8E7E)

    /// This tick's move, kept by KEEP_MOVE.
    let keptDX = Byte(0x8E84)
    let keptDY = Byte(0x8E85)
    let playerRobot = Byte(0x8E91, guess: true)
    let antennaSignal = Byte(0x8E92)
    let antennaColour = Byte(0x8E93)
    let scanPosition = Byte(0x8E94)
    let sparkToggle = Byte(0x8E95)
    let rainbowColour = Byte(0x8E96)
    let rainbowStep = Byte(0x8E97)
    let rainbowX = Byte(0x8E98)
    let rainbowBit = Byte(0x8E99)
    let pulsePhase = Byte(0x8E9A)
    let rainbowRow = Byte(0x8E9B)
    let rainbowBits = Byte(0x8E9C)
    let randomModulus = Byte(0x8E9D)
    let partsLoop = Byte(0x8E9E)
    let drawnBumpers = Table(0x8EAE)
    let drawnThrusters = Table(0x8EB2)
    let drawnSwitch = Byte(0x8EBA)
    let robotX = Byte(0x8EBB)
    let robotY = Byte(0x8EBC)

    /// A sprite the battery gauge's bar is built in.
    let batteryBar = Table(0x8EC0)

    /// The battery's charge, then the colour of the interior parts.
    let drawnBattery = Byte(0x8ED0)

    /// One byte, a temporary of both the pulsing robot and the walk.
    let pulseIndex = Byte(0x8ED2)
    let walkTemp = Byte(0x8ED2)

    /// The player's walking frame, 0-7.
    let walkFrame = Byte(0x8ED3)

    /// The object a sentry holds ($FF none; the levels' and the Toolkit's
    /// sentry code, Level 1's L1_SENTRIES): Level 1's main loop skips
    /// READ_INPUT while it is the player (0) and calls $FE25 only while it is
    /// $FF; the thrusters don't move the robot it is ($D1FD).
    let sentryHeld = Byte(0x8ED4)

    /// Each level's own code and data from here to $94FF.
    let levelData = Table(0x8EF0)

    // MARK: the levels' engine piece at $B8E0

    /// GRAB_AND_CARRY's hook (GRAB_HOOK), every tick: the wire ends on the
    /// pins of HELD_OBJECT and of the objects that follow it (a gate's, a
    /// chip's...) move by KEPT_DX/DY, the player's move, as FOLLOW_AT moves
    /// the object by it; carried onto the room's edge (x + the move 0 or
    /// $84 on, y 0 or $AF on) or out of CARRY_ROOM, a pin's wires are cut
    /// (UNSOLDER).  With nothing held CARRY_ROOM goes to 0.  The kit's and
    /// the lab's are in their $F000 pieces.
    let carryWires = Routine(0xB8E6, guess: true)
    let engB8ED = Routine(0xB8ED)

    /// The room HELD_OBJECT was taken in (CARRY_WIRES; 0 nothing held).
    let carryRoom = Byte(0x8E51, guess: true)

    /// The tools, with nothing held: a key of TOOL_KEYS, or a new press of
    /// the button on a tool lying about (TOUCHED_TOOL), takes that tool (its
    /// own again puts it away): the player and the tool object swap sprite
    /// and colour (SWAP_WITH_PLAYER), so the player looks like the tool and
    /// the tool object keeps the player's look; the tip, object $FE, takes
    /// the tool's (TOOL_TIP_COLOURS, TOOL_TIP_SPRITES).
    let takeTool = Routine(0xBDE1)

    /// TOOL_OBJECTS' index of the tool asked for.
    let toolIndex = Byte(0x8E3B)

    /// TOOL_INDEX = 2 or 1 if the player touches the remote control or the
    /// pen (OBJECTS_TOUCH), else 0.
    let touchedTool = Routine(0xBE4C)       // v2.0: nearby?
    let putToolAway = Routine(0xBE47)

    /// Swaps the sprite and colour of the player (object 0) and object Y.
    let swapWithPlayer = Routine(0xBE53)

    /// GRAB_STATE from the buttons; the kit's and the lab's own copies
    /// (their code unchecked, so the native runs in the levels only).
    let grabButton = Routine(0xBE6C, code: 0xBE6C ..< 0xBE86, md5: "32cd6fe750c2710822dc19c3d4d093ba")

    /// With the remote control in hand, a new press of the button (not on
    /// the remote's object) toggles the player's colour and REMOTE_SWITCH
    /// between 5 and 7.
    let remoteControl = Routine(0xBE86)

    /// The player's 8 walking frames.
    let playerSprites = Table(0xBEC9)

    // MARK: language card bank 2 at $D000 (moved in v1.0)

    let robotsReset = Routine(0xD000, guess: true)
    let drawRobots = Routine(0xD2BC, code: 0xD2BC ..< 0xD72B, md5: "5c944d1ce8bded60a269e6713b96dfe3")
    let drawRobot2Scan = Routine(0xD2C8)
    let drawRobot1Sparks = Routine(0xD359)
    let sparkPosition = Routine(0xD3F5)
    let randomBelowA = Routine(0xD414)
    let random = Routine(0xD429)
    let randomStep = Routine(0xD434)
    let drawBlank = Routine(0xD442)
    let drawRobot0Rainbow = Routine(0xD44D)
    let drawRobot3Pulse = Routine(0xD4CC)
    let drawRobotParts = Routine(0xD573)
    let drawRainbow = Routine(0xD6AB)
    let drawRobotInterior = Routine(0xD72B, code: 0xD72B ..< 0xD832, md5: "6d4610e3929eca44130ee349e648c8c1")
    let drawBattery = Routine(0xD783)
    let drawInteriorParts = Routine(0xD7D0)
    let robotsThrusters = Routine(0xD832, guess: true)
    let engDA44 = Routine(0xDA44)
    let engDA90 = Routine(0xDA90)

    /// The last call before the draw phase (`DrawPhase`).
    let playerInRobot = Routine(0xDD59)
    /// While the player is in a robot (PLAYER_ROBOT_Q not $FF): a white
    /// sprite above it (its X + 6, Y + 16), one of four frames from the
    /// table at $8594, the next every 8 ticks (counter $8457, frame $8E94),
    /// by a JMP to DRAW_SPRITE_COLOUR.
    let engDDD0 = Routine(0xDDD0)
    let robots4Update = Routine(0xDE10, guess: true)
    let crystals = Routine(0xDE95, guess: true)
    let crystals2 = Routine(0xDF81, guess: true)
    let playerWalkSprite = Routine(0xDFA3, code: 0xDFA3 ..< 0xDFFE, md5: "59430d4deb926c6e7c447180e4f3036d")

    // MARK: language card $E000-$FFFF

    let gatesEval = Routine(0xF04B, guess: true)
    let wiresPropagate = Routine(0xF0CC)
    let sensors = Routine(0xF44D, guess: true)
    let chipsEval = Routine(0xF56B, guess: true)
    let engF5A9 = Routine(0xF5A9)

    /// The soldering pen, called each tick while the player holds it and the
    /// copy protection passed (Docs/CopyProtection.md).  SOLDER_TOUCH acts on
    /// what the pen touches while no wire is started; SOLDER_WIRE starts a
    /// wire at the first touch (with the solder sound) and makes it at the
    /// second.
    let solderTouch = Routine(0xF5C2, guess: true)

    /// Cuts the wire of pin SOLDER_PIN (of type SOLDER_PIN_TYPE): what a
    /// new press does on a pin with a wire, with the solder sound.
    let unsolder = Routine(0xF5D3, guess: true)
    let solderWire = Routine(0xF7BE, guess: true)

    /// X not 0 if pin A is taken: a wire's target (WIRE_TO), a loose
    /// wire's, or on a chip (CHIP_PIN_OBJECTS, X the chip's object).
    let pinTaken = Routine(0xF78C, guess: true)

    /// Z clear if the pen's tip (object $FE, TOUCH_ANY) touches a pin (a
    /// sprite with a PIN_TYPES entry), the tip orange (5) then, else blue
    /// (6); on a new press SOLDER_PIN is the pin and
    /// (POINT_X, POINT_Y) where it is (PIN_DX/DY, or found where the tip is
    /// on a gate or chip).
    let tipOnPin = Routine(0xF86A, guess: true)

    /// The wire being made, white, from where it started to the tip + (2, 4).
    let drawSolderWire = Routine(0xFC2C, guess: true)
    /// The room's wires (WIRE_TO ≠ 0, in OBJ_COLOUR) and loose wires
    /// ($D1-$DF), each L-shaped from A to B: HORIZONTAL_LINE at A's y, then
    /// VERTICAL_LINE at B's x (Docs/WorldFormat.md, *Wires*).
    let drawWires = Routine(0xFC62)
    let keepMove = Routine(0xFE18, code: 0xFE18 ..< 0xFE25, md5: "5f7d7208256634c40d8a61c77538e101")
    let engFE25 = Routine(0xFE25)

    // MARK: v2.0's own

    // The chips (Docs/Engine.md, *Chips*), mapped in v2.0 first; kept by
    // Data/ro_port20.py when it writes the class again.

    /// The part of the chip being run (CHIP_RUN's program pointer, past each
    /// part by CHIP_ADVANCE) and the start of that chip, nested or not: its
    /// outputs' offsets count from it.
    let chipPart = Word(0x20)
    let chipBase = Word(0x22)

    /// CHIP_RUN's stack of chips, high and low bytes: entry 0 the chip
    /// CHIPS_EVAL runs (its page), then each nested chip being run.
    let chipNestHigh = Table(0xBF49)
    let chipNestLow = Table(0xBF71)

    /// The chips' pages: chip n's program at $D000 + $400n ($D0, $D4 ...
    /// $EC; chips 0-3 in language card bank 1, 4-7 at $E000-$EFFF).
    let chipPages = Table(0xF000)

    /// The entries on CHIP_NEST_HIGH/LOW above the first.
    let chipNestDepth = Byte(0xF04A)

    /// CHIP_PART += A.
    let chipAdvance = Routine(0xF1FA)

    /// Outputs waiting on the stack for CHIP_FLUSH (address and value each).
    let chipQueued = Byte(0xF206)

    /// The value an output list writes.
    let chipValue = Byte(0xF207)

    /// Runs the chip at CHIP_PART: opcodes 1-3 AND, XOR, OR of two input
    /// bytes, 4 NOT, 5 a flip-flop, 6 a nested chip, 7 the nodes and the end.
    let chipRun = Routine(0xF208)

    /// Writes CHIP_VALUE to an output list (offsets from CHIP_BASE, $FF
    /// ends it): at once to a byte at or after CHIP_PART, else queued.
    let chipOutputs = Routine(0xF2D9)

    /// The same, all at once (CHIP_FLUSH's).
    let chipOutputsNow = Routine(0xF345)

    /// Opcode 7: each list copies its first byte to the others at once; an
    /// empty list ends the chip: CHIP_FLUSH, then on in the chip it is
    /// nested in.
    let chipNodes = Routine(0xF36A)

    /// Writes the queued outputs, last queued first.
    let chipFlush = Routine(0xF3EB)

    /// Opcode 6: CHIP_FLUSH, the nested chip onto the stack, run from its
    /// program (its start + 8).
    let chipNested = Routine(0xF415)

    /// CHIPS_EVAL's chip, 7 down to 0.
    let chipIndex = Byte(0xF56A)

    /// Each tick after the chips (CHIPS_EVAL's JSR at $F59F; the world's
    /// code's at $090C): the values between the chips' pin bytes and their
    /// wires, for each chip object and pin (CHIP_PIN_BASE).  An input pin
    /// (chip table 1) whose wire goes to an object but a chip takes that
    /// object's colour as its byte ($8389: colour → 0/1); one with no wire
    /// (CHIP_PIN_OBJECTS 0) keeps its byte.  An output pin's byte goes to
    /// the wire's other end, a chip's pin byte at once ($F526).
    let chipPinsUpdate = Routine(0xF44D)

    /// A chip's output pin's wire (X its CHIP_PIN_OBJECTS entry), L-shaped
    /// like DRAW_WIRES' from the pin tables' A and B in LINE_COLOUR: its
    /// one caller, CHIP_PINS_UPDATE ($F4E6), draws each output pin's wire in the
    /// current room; DRAW_WIRES draws the input pins' (their other ends').
    let drawChipWire = Routine(0xF547, code: 0xF547 ..< 0xF56A, md5: "7dc3353485293478c7076680669d49c4")

    /// A chip's pins' wires, 8 per chip (chips are objects $E7-$EE, chip n
    /// from 8n), as DRAW_CHIP_WIRE draws them: A on the chip's pin, B the
    /// other end (LINE_X1/Y1, LINE_X2/Y2).  CARRY_WIRES moves them with the chip.
    let chipWireAY = Table(0x8B9A)
    let chipWireBY = Table(0x8BDA)
    let chipWireAX = Table(0x8C1A)
    let chipWireBX = Table(0x8C5A)

    /// Per chip object ($E7-$EE): its first entry in CHIP_PIN_OBJECTS and
    /// in the chip table, 8n.
    let chipPinBase = Table(0x8370)
}
