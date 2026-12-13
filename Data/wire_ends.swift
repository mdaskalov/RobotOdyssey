import Apple2Kit
import Foundation

/// Debug: a room's pin objects and the wires the page draws, with the way
/// each end leaves (`PinDirection`), in every world that has chip pins there.
/// Usage: wire_ends SIDE_A.dsk SIDE_B.dsk [room=HEX] [ticks=N]
@main
struct WireEnds {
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
        let room = option("room").flatMap { Int($0, radix: 16) } ?? 0x09
        let ticks = option("ticks").flatMap(Int.init) ?? 4
        let (worlds, _) = WorldBuilder(disks: disks).buildAll()
        func hex(_ v: Int) -> String { String(format: "$%02X", v) }
        for world in worlds.prefix(1) {
            let mem = world.mem
            var o = Int(mem[\.roomFirstObject, room]), objs: [Int] = []
            while o != 0xFF && objs.count < 0xFF { objs.append(o); o = Int(mem[\.objNext, o]) }
            guard objs.contains(where: { (0x21 ... 0x28).contains(mem[\.objSprite, $0]) }) else { continue }
            print("== \(world.id) room \(hex(room))")
            guard let loop = try? GameScreen(world: world).loop(room: room) else { print("no loop"); continue }
            var cycles = loop.cycles
            for _ in 0 ..< ticks {
                cycles += UInt64(Apple2Machine.clock / 10)
                try loop.run(until: cycles, finishingTick: true)
            }
            let m = loop.apple.cpu.mem
            for o in objs {
                print("obj \(hex(o)) sprite \(hex(Int(m[\.objSprite, o]))) x \(m[\.objX, o]) y \(m[\.objY, o])")
            }
            do { let symbols = world.symbols
                for o in 0 ..< 0x100 where m[\.objRoom, o] == room && m[symbols.wireTo.address + o] != 0 {
                    print("wire of \(hex(o)) (sprite \(hex(Int(m[\.objSprite, o]))) x \(m[\.objX, o]) y \(m[\.objY, o])): to \(hex(Int(m[symbols.wireTo.address + o]))) A (\(m[symbols.wireAX.address + o]),\(m[symbols.wireAY.address + o])) B (\(m[symbols.wireBX.address + o]),\(m[symbols.wireBY.address + o]))")
                }
            }
            for w in loop.shownFrame().wires {
                print("wire (\(w.a.x),\(w.a.y)) \(w.from)\(w.fromChip ? " chip" : "") -> (\(w.b.x),\(w.b.y)) \(w.to)\(w.toChip ? " chip" : "")")
            }
            // The ends shifted with everything (as a moved chip and its wire ends), line by line.
            for w in loop.shownFrame().wires where w.fromChip || w.toChip {
                var row = ""
                for dy in -4 ... 4 {
                    let p = PinDirection.pin(x: w.a.x, y: w.a.y + dy, toward: w.b.x, room: room, in: m)
                    row += " \(dy):\(p.direction)"
                }
                print("A (\(w.a.x),\(w.a.y)) end moved alone:\(row)")
            }
        }
    }
}
