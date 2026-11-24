// Checks the robot drawing's port (`RobotDrawing`), which draws the robots on
// the native layer, against the original: in every world of the given disks,
// after its start-up, DRAW_ROBOTS and DRAW_ROBOT_INTERIOR are called many
// times on the 6502 (no natives) and run by the port on a copy of the same
// memory, each time with the robots' state made up at random (the current
// room one with a robot in it or a robot's interior, thrusters, bumpers,
// grabbers, battery, switch, the animation counters, the random generator,
// the page drawn on).  Memory must end up the same, byte for byte (the stack
// page aside: the call's own), and every bit the code changed on the page
// must be one the port notes as written (`RobotDrawing.run`).
//
// Build and run with robot_check.sh (compiles this file together with the
// app's sources).  Usage: robot_check.sh SIDE_A.dsk SIDE_B.dsk [TRIALS]
import Apple2Kit
import Foundation
import MOS6502

@main
enum RobotCheck {
    static var failures = 0

    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        var args = Array(CommandLine.arguments.dropFirst())
        let trials = args.last.flatMap(Int.init) ?? 300
        if Int(args.last ?? "") != nil { args.removeLast() }
        var set = DiskSet(version: nil)
        for p in args {
            let d = try DiskImage(name: (p as NSString).lastPathComponent, data: Data(contentsOf: URL(fileURLWithPath: p)))
            if case .programSide(let side, let version) = d.role {
                set.version = version
                if side == .a { set.sideA = d } else { set.sideB = d }
            }
        }
        let (worlds, errors) = WorldBuilder(disks: set).buildAll()
        errors.forEach { print("build error: \($0)") }
        for world in worlds {
            guard let variant = world.codeCheck?.variant else { print("\(world.id): unknown version"); continue }
            switch variant.symbols {
            case let map as LevelsSymbols: try check(world, map, trials)
            case let map as KitSymbols: try check(world, map, trials)
            case let map as LabSymbols: try check(world, map, trials)
            default: break
            }
        }
        print("\(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }

    static func check<Map: EngineSymbols>(_ world: World, _ map: Map, _ trials: Int) throws {
        guard let phase = DrawPhase(in: world.mem) else { print("\(world.id): no main loop"); return }
        let machine = Machine(memory: world.mem, bank1: world.bank1, variant: world.codeCheck?.variant)
        machine.stirRandom()
        machine.apple.cpu.sp = 0xFF
        try machine.apple.cpu.call(UInt16(GameSymbols.address(\.worldStart)), stopAt: [UInt16(phase.loopStart)], maxSteps: 2_000_000)
        let start = machine.apple.cpu.mem
        let robots = Array(Robot.all(map.build))
        var rng = SystemRandomNumberGenerator()
        var drawn = 0, written = 0, failed = 0
        for trial in 0 ..< trials {
            let interior = trial % 3 == 2
            var mem = start
            mem.withUnsafeMutableBufferPointer { b in
                let m = RAM(b.baseAddress!, map: map)
                let robot = robots.randomElement(using: &rng)!
                m.currentRoom = interior ? robot.interiorRoom : m.objRoom[robot.body]
                for r in robots {
                    for k in 0 ..< 4 {
                        m.robotThrusters[r.state + k] = UInt8.random(in: 0 ... 4, using: &rng)
                        m.robotBumpers[r.state + k] = UInt8.random(in: 0 ... 7, using: &rng)
                        m.robotGrabbers[4 * r.rawValue + k] = UInt8.random(in: 0 ... 4, using: &rng)
                    }
                    m.robotBattery[r.state] = UInt8.random(in: 0 ... 15, using: &rng)
                    m.robotSwitch[r.state] = UInt8.random(in: 0 ... 1, using: &rng)
                }
                for v in [\Map.scanPosition, \.sparkToggle, \.rainbowColour, \.rainbowStep] {
                    m[v] = UInt8.random(in: 0 ... 0x0D, using: &rng)
                }
                m.rainbowColour = UInt8.random(in: 4 ... 7, using: &rng)
                m.randomLow = UInt8.random(in: 1 ... 255, using: &rng)
                m.randomHigh = UInt8.random(in: 0 ... 255, using: &rng)
            }
            if Bool.random(using: &rng) { flipPage(&mem) }
            for (name, routine, draw) in routines(map) where (name == "DRAW_ROBOT_INTERIOR") == interior {
                let cpu = machine.apple.cpu
                cpu.mem = mem
                cpu.sp = 0xFF
                try cpu.call(UInt16(routine.address))
                let original = cpu.mem
                var port = mem
                let (bits, base) = RobotDrawing.run(&port, map, draw)
                drawn += 1
                written += bits.count { $0 != 0 }
                var problems: [String] = []
                let differ = (0 ..< 0x10000).filter { $0 >> 8 != 1 && original[$0] != port[$0] }
                if !differ.isEmpty {
                    problems.append("memory differs at " + differ.prefix(8).map { String(format: "$%04X", $0) }.joined(separator: " ")
                                    + (differ.count > 8 ? " … (\(differ.count))" : ""))
                }
                let unnoted = (0 ..< PageLayers.pageSize).filter { (original[base + $0] ^ mem[base + $0]) & ~bits[$0] != 0 }
                if !unnoted.isEmpty {
                    problems.append("page bits changed but not noted at " + unnoted.prefix(4).map {
                        String(format: "$%04X before %02X after %02X port %02X noted %02X", base + $0, mem[base + $0], original[base + $0], port[base + $0], bits[$0])
                    }.joined(separator: ", "))
                }
                if !problems.isEmpty {
                    failed += 1
                    if failed <= 5 { print("  \(world.id) trial \(trial) \(name): " + problems.joined(separator: "; ")) }
                }
            }
        }
        failures += failed
        print("\(world.id) (\(map.build)): \(drawn) drawings, \(written) bytes noted, \(failed) failed")
    }

    static func routines<Map: EngineSymbols>(_ map: Map) -> [(String, Routine, (RobotDrawing<Map>) -> Void)] {
        [(map.name(of: \.drawRobots), map.drawRobots, { $0.drawRobots() }),
         (map.name(of: \.drawRobotInterior), map.drawRobotInterior, { $0.drawRobotInterior() })]
    }

    /// The engine drawing on the other page: LINE_HIGH_TABLE's pointer to
    /// the other table of high bytes, if the world's FLIP_PAGE keeps two
    /// (else the table itself: each high byte moved by $20).
    static func flipPage(_ mem: inout [UInt8]) {
        let table = mem[\.lineHighTable]
        for y in 0 ..< 192 { mem[table + y] ^= 0x60 }
    }
}
