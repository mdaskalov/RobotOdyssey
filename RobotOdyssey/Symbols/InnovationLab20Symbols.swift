import Apple2Kit
import Foundation

/// The Innovation Lab's own code (v2.0, side B) by name: its burner, in the
/// world's code ($0A44-$0AFD, $8200-$94FD), and the burner's data in the
/// world image.  Chip Design runs the same engine (`Lab20Symbols`) with
/// other code there.  IL_ in RobotOdysseyLab_v2.0.sym (Docs/Engine.md, *The
/// burner*).
nonisolated final class InnovationLab20Symbols: SharedSymbolMap {
    static let map = InnovationLab20Symbols()

    /// The burner, from the main loop every tick: a burn's flashes, the
    /// burn error's message; else, with no tool in hand, the player in the
    /// Burner Room ($06), the prototype in its place with no wire on its
    /// outer pins and a chip in the socket with none on its pins, a press of
    /// BURN_BUTTON burns the prototype into the chip: its flashes start,
    /// the program is made, a program too long (BURN_ERROR) leaves the chip
    /// empty.
    let burnerTick = Routine(0x9345, code: 0x9345 ..< 0x946F, md5: "1362917cca976f456e26c4806da7b94b")
    /// Carry set (and GRAB_STATE $FF) on a new press with the player on the
    /// burner's button, x $70-$80, y $10-$22.
    let burnButton = Routine(0x9449)
    /// The burner's tick after a press, from the first flash on: the
    /// compile into BURNER_CHIP's page (BURN_PAGE), the steps below, a
    /// program too long BURN_ERROR; the pins' directions (BURN_PIN_DIRECTIONS);
    /// RTS.  The viewer runs it on a copy for the prototype's program
    /// (`ReverseBurn.burnPrototype`).
    let burnCompile = Routine(0x93E9)
    /// Carry set with the prototype (object 1) in its place, x $14-$3B,
    /// y $38-$7F (and put there, x $18 y $5C, unless held) and no wire on
    /// its outer pins (PROTOTYPE_UNWIRED).
    let prototypeInPlace = Routine(0x946F)
    let prototypeUnwired = Routine(0x949F)
    /// Carry set with chip Y in the socket, x $4C-$63, y $28-$51, and no wire on its pins (CHIP_UNWIRED).
    let chipInSocket = Routine(0x94BE)
    let chipUnwired = Routine(0x94DD)
    /// The burn's flashes: the first call starts 7 (BURN_FLASHES, BURNER_CHIP's
    /// object and BURN_BUTTON_COLOUR orange), each tick after shows the next
    /// colour (BURN_COLOURS) with its sound (WORLD_SOUND 9, room 6), the last
    /// its own (10) and the button white.
    let burnFlash = Routine(0x908D, code: 0x908D ..< 0x90CC, md5: "13e9c3967e615ac58391f762eece922b")
    let burnColours = Table(0x70DC)
    /// The burn's steps (Engine.md): the prototype's parts in order, walked
    /// back from its output pins along the wires; the nested chips'
    /// offsets; the parts; the nodes; the pins.
    let burnCollect = Routine(0x90CC)
    let burnNestedOffsets = Routine(0x89B0)
    let burnParts = Routine(0x8AA3)
    let burnNodes = Routine(0x8E20)
    let burnPins = Routine(0x906D)
    /// The burnt chip's pin directions (CHIP_PINS) from the prototype's
    /// inner pins' sprites (PIN_DIRECTIONS by their PIN_TYPES entry).
    let burnPinDirections = Routine(0x9319)
    let pinDirections = Table(0x7AEF)
    /// Each tick while BURN_ERROR counts down: CHIP TOO COMPLEX (text 9)
    /// shown and hidden in turn, with a sound.
    let burnErrorBlink = Routine(0x0AB9)
    /// The chip burnt empty: EMPTY_CHIP's bytes at BURN_PAGE, BURNER_CHIP's
    /// length 11, its pins unused (also the Chips pane's wipe of a chip,
    /// `ReverseBurn.wipe(chip:)`).
    let burnEmptyChip = Routine(0x0A87)
    /// $0B after a failed burn (the program too long), then down to 0 by
    /// BURN_ERROR_BLINK.
    let burnError = Byte(0x7AEE)
    /// The page of the chip being burnt (its CHIP_PAGES entry).
    let burnPage = Byte(0x7AB3)
    /// The prototype's 8 inner pins (room $0C), in a chip's stored order:
    /// pins 1-4 down the left wall, then 8-5 down the right.
    let prototypePins = Table(0x7ABC)
    /// Per chip object ($E7-$EE): its program's length, low and high bytes
    /// (what a burn copies of a nested chip).
    let chipLengthsLow = Table(0x79B1)
    let chipLengthsHigh = Table(0x79B9)
}
