import Apple2Kit
import Foundation

/// Debug: the player carries a chip in a room one step (a key, Ctrl-I up by
/// default) with smooth movement: per display frame, the chip's place, the
/// wire ends on it, and the ways the in-between frame's wires leave the chip.
/// Usage: wire_carry SIDE_A.dsk SIDE_B.dsk [world=level1] [room=9] [chip=E8] [key=09] [frames=40]
@main
struct WireCarry {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        var disks = DiskSet(version: nil)
        for filename in args.prefix(2) {
            let url = URL(fileURLWithPath: filename)
            let disk = try DiskSectors(name: url.lastPathComponent, data: Data(contentsOf: url))
            if case .programSide(let side, let version) = disk.role {
                disks.version = version
                if side == .a { disks.sideA = disk } else { disks.sideB = disk }
            }
        }
        func option(_ name: String) -> String? {
            args.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        let worldID = option("world") ?? "level1"
        let room = option("room").flatMap { Int($0, radix: 16) } ?? 0x09
        let chip = option("chip").flatMap { Int($0, radix: 16) } ?? 0xE8
        let key = option("key").flatMap { UInt8($0, radix: 16) } ?? 0x09
        let frames = option("frames").flatMap(Int.init) ?? 40
        let (worlds, _) = WorldBuilder(disks: disks).buildAll()
        guard let world = worlds.first(where: { $0.id == worldID }) else { fatalError("no world") }
        let symbols = world.symbols
        let loop = try GameScreen(world: world).loop(room: nil)
        var mem: [UInt8] { loop.apple.cpu.mem }
        // The player in the room, holding the chip from below-left.
        let cx = Int(mem[\.objX, chip]), cy = Int(mem[\.objY, chip])
        loop.apple.cpu.mem[\.objRoom, 0] = UInt8(room)
        loop.apple.cpu.mem[\.objX, 0] = UInt8(cx - 8)
        loop.apple.cpu.mem[\.objY, 0] = UInt8(cy - 20)
        loop.apple.cpu.mem[\.heldObject] = UInt8(chip)
        loop.apple.cpu.mem[\.grabbedObject] = UInt8(chip)
        loop.apple.cpu.mem[\.heldDX] = 8
        loop.apple.cpu.mem[\.heldDY] = 20
        let delta = UInt64(Apple2Machine.clock / 60)
        var cycles = loop.cycles
        // Wires (owned by other objects) with an end on the chip.
        func ends() -> String {
            var s = ""
            for o in 0 ..< 0x100 where mem[\.objRoom, o] == room && Int(mem[symbols.wireTo.address + o]) == chip {
                s += " (\(mem[symbols.wireAX.address + o]),\(mem[symbols.wireAY.address + o]))"
            }
            return s
        }
        for f in 0 ..< frames {
            if f == 10 { loop.apple.keyDown(key, id: 1) }
            if f == 12 { loop.apple.keyUp(id: 1) }
            cycles += delta
            try loop.run(until: cycles, finishingTick: true)
            let between = try loop.inBetween(at: cycles)
            let frame = between ?? loop.shownFrame()
            let chipWires = frame.wires.filter { $0.fromChip || $0.toChip }
                .map { w in w.points.map { "\($0.x - w.a.x),\($0.y - w.a.y)" }.joined(separator: "/") }.joined(separator: " ")
            print("f\(f) tick \(loop.ticks) \(between != nil ? "IN" : "  ") chip (\(mem[\.objX, chip]),\(mem[\.objY, chip])) player (\(mem[\.objX, 0]),\(mem[\.objY, 0])) ends\(ends()) | \(chipWires)")
        }
    }
}
