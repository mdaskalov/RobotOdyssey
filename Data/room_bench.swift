import Apple2Kit
import CoreGraphics
import Foundation

/// Headless CPU benchmark of what the viewer does each display frame in a
/// room: run the game loop to the clock, the in-between frame (smooth
/// movement), `Screen.images` and the thumbnail when the page changed.
/// Usage: room_bench SIDE_A.dsk SIDE_B.dsk [frames=600] [world=level1]
///        [room=2] [no-smooth] [playing]
/// `playing`: the player is put in the room (else the loop observes it).
@main
struct RoomBench {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        var disks = DiskSet(version: nil)
        for filename in args.prefix(2) {
            let url = URL(fileURLWithPath: filename)
            let disk = try DiskImage(name: url.lastPathComponent, data: Data(contentsOf: url))
            if case .programSide(let side, let version) = disk.role {
                disks.version = version
                if side == .a { disks.sideA = disk } else { disks.sideB = disk }
            }
        }
        func option(_ name: String) -> String? {
            args.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        let count = option("frames").flatMap(Int.init) ?? 600
        let worldID = option("world") ?? "level1"
        let room = option("room").flatMap { Int($0, radix: 16) } ?? 0x02
        let smooth = !args.contains("no-smooth"), playing = args.contains("playing")
        let (worlds, errors) = WorldBuilder(disks: disks).buildAll()
        precondition(errors.isEmpty, errors.joined(separator: "\n"))
        guard let world = worlds.first(where: { $0.id == worldID || $0.id.hasSuffix("/" + worldID) }) else {
            fatalError("no world \(worldID)")
        }
        let loop = try GameScreen(world: world).loop(room: playing ? nil : room)
        if playing { loop.apple.cpu.mem[\.objRoom, 0] = UInt8(room) }
        let delta = UInt64(Apple2Machine.clock / 60)
        var cycles = loop.cycles
        var previous: (HiresScreen, [DrawnText])?
        var run = 0.0, tween = 0.0, render = 0.0, tweens = 0, images = 0
        func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        let start = now()
        for _ in 0 ..< count {
            let t0 = now()
            cycles += delta
            try loop.run(until: cycles, finishingTick: true)
            _ = loop.takeSpeaker()
            let t1 = now()
            let between = smooth ? try loop.inBetween(at: cycles) : nil
            if between != nil { tweens += 1 }
            let frame = between ?? loop.shownFrame()
            let t2 = now()
            run += t1 - t0
            tween += t2 - t1
            if let previous, previous.0 == frame.screen, previous.1 == frame.texts { continue }
            previous = (frame.screen, frame.texts)
            _ = Screen.images(frame.screen, groups: [0 ... 1, 2 ... 2])
            if frame.hasNatives { _ = Screen.thumbnail(frame.screen) }
            images += 1
            render += now() - t2
        }
        let total = now() - start, seconds = Double(count) / 60
        func ms(_ t: Double) -> String { String(format: "%7.1f ms", t * 1000) }
        print("\(world.id) room $\(String(room, radix: 16)) \(playing ? "playing" : "observed")\(smooth ? "" : " no-smooth"): "
              + "\(count) frames, \(tweens) in-between, \(images) images, shown room \(loop.shownRoom.map { String($0, radix: 16) } ?? "-")")
        print("  run \(ms(run))  in-between+frame \(ms(tween))  images \(ms(render))  total \(ms(total))"
              + String(format: "  = %.2f %% of a core", total / seconds * 100))
    }
}
