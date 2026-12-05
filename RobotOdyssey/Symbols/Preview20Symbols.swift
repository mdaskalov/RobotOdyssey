import Apple2Kit
import Foundation

/// Robotropolis Preview's engine (side B) by name: the kit's of v2.0
/// (`Kit20Symbols`) cut down and put together anew – the robots, their
/// circuits and drawing, the wires, without the player's tools
/// (`ToolSymbols`) – each address carried over by `Data/ro_port20.py`
/// (the kit's code found where it moved), the code fingerprints the
/// Preview's; then its own: the demo engine that runs the world's tick,
/// the message windows (Docs/DiskLayout.md, *Robotropolis Preview*).
/// With `GameSymbols`, its parent, all the Preview has
/// (RobotOdysseyPreview_v2.0.sym).  Regenerate rather than edit, but for
/// the part from `// MARK: the Preview's own` on.
nonisolated final class Preview20Symbols: GameSymbols, EngineSymbols, @unchecked Sendable {
    let build = EngineBuild.preview
    let version = Version.v2_0

    // MARK: robots and circuits, in the world's code ($14C0-$1FFF)

    // The robot drawing's tables (Docs/Robots.md).
    let grabberDX = Table(0x1CBE)
    let grabberDY = Table(0x1CC2)
    let scanDX = Table(0x1CFA)
    let sparkDX = Table(0x1D08)
    let sparkDY = Table(0x1D0B)

    /// The 10 parts drawn inside a robot: sprite pointer low and high bytes, x, y.
    let partSpritesLow = Table(0x1D10)
    let partSpritesHigh = Table(0x1D1A)
    let partX = Table(0x1D24)
    let partY = Table(0x1D2E)

    /// Flame sprite pointers per thruster, for thruster values 1, 2 and 3 on:
    /// 8 bytes each, the 4 low bytes then the 4 high bytes.
    let flameSprites = Table(0x1D40)
    let flameDX = Table(0x1D58)
    let flameDY = Table(0x1D5C)
    let dotSprite = Sprite(0x1E8E)
    let blankSprite = Sprite(0x1E9E)

    /// Two spark patterns (robot 1).
    let sparkSprites = Sprite(0x1EAE)
    let windowSprite = Sprite(0x1ECE)
    let antennaSprite = Sprite(0x1EDE)
    let signalSprite = Sprite(0x1EEE)

    /// The wires: the object at the other end, then the ends' coordinates,
    /// 256 each; loose wires from +$466 (World.wire).
    let wireTo = Table(0x14C0)
    let wireAX = Table(0x15C0)
    let wireBX = Table(0x16C0)
    let wireAY = Table(0x17C0)
    let wireBY = Table(0x18C0)

    /// The tool in the player's hand, from TOOL_OBJECTS (TAKE_TOOL at
    /// $BE6D): $00 none, $FD the soldering pen (Docs/CopyProtection.md), $FC
    /// the remote control.
    let toolMode = Byte(0x1ACE, guess: true)

    /// The robots' state: 4 grabbers per robot, then $1A bytes per robot
    /// (`Robot.stateSize`) with the thrusters, bumper colours, battery and switch.
    let robotGrabbers = Table(0x1ADF)
    let robotState = Table(0x1AEB)
    let robotThrusters = Table(0x1AF7)
    let robotBumpers = Table(0x1AFB)
    let robotBattery = Table(0x1B03)
    let robotSwitch = Table(0x1B04)

    /// 0 without a button, 1 on a new press, 2 once the grab code is done.
    let grabState = Byte(0x1B40)

    /// The pin a wire was started at (SOLDER_WIRE; 0 none), and its PIN_TYPES entry.
    let solderPin = Byte(0x1B42, guess: true)

    // The robot drawing's variables: the robot being drawn and its parts.
    let drawnGrabbers = Table(0x1B97)
    let partIndex = Byte(0x1BE7)

    /// This tick's move, kept by KEEP_MOVE.
    let keptDX = Byte(0x1BE8)
    let keptDY = Byte(0x1BE9)
    let antennaSignal = Byte(0x1BA7)
    let antennaColour = Byte(0x1BA8)
    let scanPosition = Byte(0x1BA9)
    let sparkToggle = Byte(0x1BAA)
    let rainbowColour = Byte(0x1BAB)
    let rainbowStep = Byte(0x1BAC)
    let rainbowX = Byte(0x1BAD)
    let rainbowBit = Byte(0x1BAE)
    let rainbowRow = Byte(0x1BAF)
    let rainbowBits = Byte(0x1BB0)
    let randomModulus = Byte(0x1BB1)
    let partsLoop = Byte(0x1BB2)
    let drawnBumpers = Table(0x1BC2)
    let drawnThrusters = Table(0x1BC6)
    let drawnSwitch = Byte(0x1BCE)
    let robotX = Byte(0x1BCF)
    let robotY = Byte(0x1BD0)

    /// A sprite the battery gauge's bar is built in.
    let batteryBar = Table(0x1BD5)

    /// The battery's charge, then the colour of the interior parts.
    let drawnBattery = Byte(0x1BE5)

    // MARK: carrying and grabbing (in the levels the piece at $B8E0)

    /// GRAB_STATE from the buttons; the kit's and the lab's own copies
    /// (their code unchecked, so the native runs in the levels only).
    let grabButton = Routine(0xDAFA)

    // MARK: language card bank 2 at $D000 (moved in v1.0)

    let drawRobots = Routine(0xD2B1, code: 0xD2B1 ..< 0xD785, md5: "b7fc8df75b6591f9fc2a5b928fb86279")
    let drawRobot2Scan = Routine(0xD2C1)
    let drawRobot1Sparks = Routine(0xD3DD)
    let sparkPosition = Routine(0xD482)
    let randomBelowA = Routine(0xD4A1)
    let random = Routine(0xD4B6)
    let randomStep = Routine(0xD4C1)
    let drawRobot0Rainbow = Routine(0xD4CF)
    let drawRobotParts = Routine(0xD5CD)
    let drawRainbow = Routine(0xD705)
    let drawRobotInterior = Routine(0xD785, code: 0xD785 ..< 0xD879, md5: "e34937848565c1bf45b5f0b3131d7f57")
    let drawBattery = Routine(0xD7C8)
    let drawInteriorParts = Routine(0xD816)

    // MARK: the Preview's own

    // The world's code ($0803-$13B0): the Preview is one world, so its code
    // is named here.

    /// The world's tick, the body of the main loop the other worlds have:
    /// PLAY_DEMO calls it again and again, it returns after PLAY_SOUNDS.
    /// Its draw phase has no PLAYER_IN_ROBOT: `LDA OBJ_ROOM / STA
    /// CURRENT_ROOM / JSR DRAW_ROOM_TILES` up to FLIP_PAGE (`DrawPhase`).
    let tick = Routine(0x0860)

    /// Not 0: the demo script moves the player (DEMO_INPUT, each tick); 0
    /// while the world's own code moves things on its own, which sets it to
    /// $FF again when it is done.
    let demoDrives = Byte(0x1096, guess: true)

    /// LAST_KEY's keys (the demo script's): Q back to the menu (TO_MENU), P
    /// the next message (NEXT_MESSAGE): at once while DRAW_PAGE is 0, else
    /// in the next tick (MESSAGE_PENDING bit 7 until then).
    let demoKeys = Routine(0x0995, guess: true)
    let messagePending = Byte(0x8797, guess: true)

    /// MENU_MODE 1 (the menu), `JMP (RESET_VECTOR)`: back to the loader.
    /// WORLD_SOUND ($0806) jumps here too: the Preview has no sounds of its own there.
    let toMenu = Routine(0x09CE)

    // The demo engine ($E000-$E0CD): a script per tour, read entry by
    // entry, one each tick while DEMO_DRIVES.  An entry: $77 the end; a
    // byte with low nibble 7 and high nibble not 0, buttons (bit 7
    // BUTTON_A, bit 6 BUTTON_B), the next entry read in the same tick; $07
    // a key, the next byte LAST_KEY; any other byte a joystick move, the
    // high nibble through STICK_MOVE_Y, the low through STICK_MOVE_X.

    /// The script's next entry, and 1 once it has ended.
    let demoPointer = Word(0xE000)
    let demoEnded = Byte(0xE004)

    /// Script A of the table at Y:X (WORLD_START: script 0 of DEMO_SCRIPTS):
    /// TICK until the script has ended.  WORLD_START then goes to TO_MENU.
    let playDemo = Routine(0xE005)

    /// The tick's input while DEMO_DRIVES (in place of READ_INPUT): the
    /// next entry (DEMO_ENTRY, with language card bank 1 read), then
    /// READ_INPUT's move (MOVE_PLAYER) with INPUT_DEVICE 1.
    let demoInput = Routine(0xE035)

    /// The script's next entry into LAST_KEY, BUTTON_A, BUTTON_B, MOVE_DX,
    /// MOVE_DY; DEMO_ENDED at $77.
    let demoEntry = Routine(0xE047)
    let demoStep = Routine(0xE0B2)

    /// A joystick byte as a move: X from its low nibble (STICK_MOVE_X), Y
    /// from its high one (STICK_MOVE_Y).
    let stickMove = Routine(0xE0BB)

    /// The scripts, by number: each one's offset from the table.
    let demoScripts = Table(0x9000)

    // The message windows: bytecode in the world ($8880-$8CBF), run by an
    // interpreter of their own ($E470-$F03F) that draws the windows, their
    // texts (its own font) and waits for the keys that page through them;
    // not DRAW_TEXT, which draws the rooms' texts as in every world.

    /// Jumps to where the messages go on (MESSAGE_RESUME): `PHA PHA RTS`.
    let nextMessage = Routine(0x8880, guess: true)

    /// The next message's address − 1, high byte first (`nextMessage`).
    let messageResume = Table(0x8CBB, guess: true)

    /// Runs the bytecode after the JSR (opcode 0 ends it): each byte an
    /// opcode, its routine by SCRIPT_OPS_LOW/HIGH, its operands after it.
    let runScript = Routine(0xE470)
    let scriptPointer = Word(0xE0)
    let scriptOpsHigh = Table(0xE5F6, guess: true)
    let scriptOpsLow = Table(0xE60F, guess: true)
}
