import Apple2Kit
import Foundation
import MOS6502

// A sound of a world's table alone, to listen to (the world panel's sound
// table): PLAY_SOUNDS ($9F3C) plays it as original 6502 code, which clicks
// the speaker ($C030) with PLAY_TONE ($9EBB) or PLAY_NOISE ($9E7A).
// Docs/Sound.md.

nonisolated extension Machine {
    /// A machine with `world`'s memory and the sound `p` alone in the queue
    /// (slot 7), as a main loop calls PLAY_SOUNDS with it: the sound on, for
    /// every room.  A noise starts with the shift register at 0 and the
    /// sweep counter (Y) at 0, as FLIP_PAGE leaves it every other tick; in
    /// the game both go on from what came before.
    static func playing(_ p: Sound.Parameters, in world: World, variant: Variant? = nil) -> Machine {
        let machine = Machine(memory: world.mem, bank1: world.bank1, variant: variant)
        let cpu = machine.apple.cpu
        let slot = 7
        cpu.mem[\.soundFlags, slot] = p.kind.rawValue
        cpu.mem[\.soundLengths, slot] = p.length
        cpu.mem[\.soundSweeps, slot] = p.sweep
        cpu.mem[\.soundPitches, slot] = p.pitch
        cpu.mem[\.soundRooms, slot] = 0xFF
        cpu.mem[\.soundQueue] = UInt8(slot)
        cpu.mem[\.soundOn] = 1
        cpu.mem[\.lastKey] = 0
        cpu.mem[\.noiseLow] = 0
        cpu.mem[\.noiseHigh] = 0
        cpu.y = 0
        cpu.sp = 0xF0
        return machine
    }
}

nonisolated extension Sound {
    /// `p` as PLAY_SOUNDS plays it alone in `world` (`Machine.playing`):
    /// its clicks by cycle from the entry of PLAY_TONE or PLAY_NOISE, and
    /// the cycles up to its RTS.
    static func play(_ p: Parameters, in world: World) throws -> Played {
        let machine = Machine.playing(p, in: world)
        let cpu = machine.apple.cpu
        let generators = [GameSymbols.address(\.playTone), GameSymbols.address(\.playNoise)].map { UInt16($0) }
        try cpu.call(UInt16(GameSymbols.address(\.playSounds)), stopAt: Set(generators))
        let start = cpu.cycles
        let sp = cpu.sp
        machine.apple.clicks = []
        while cpu.sp <= sp { try cpu.step() }          // up to its RTS
        return Played(parameters: p, name: GameSounds.name(for: p), start: 0, cycles: cpu.cycles - start,
                      clicks: machine.apple.clicks!.map { UInt32($0 - start) })
    }
}
