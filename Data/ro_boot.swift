// Boots a program disk on Apple2Kit's machine headless, its Disk II reading
// the image (a .woz with its bits and copy protection), with no ROMs: hooks
// stand in for the Disk II boot ROM's two entries and the monitor's PREAD.
// For looking at a loader we don't know yet (v2.0): where it runs, what it
// calls, memory dumps and screens at given times or addresses.  Build and
// run with ro_boot.sh (usage there).
import CoreGraphics
import Foundation
import ImageIO
import Apple2Kit
import MOS6502

@main
struct Boot {
    /// Physical sector → sector of a DOS-order .dsk.
    static let dosOrder = [0x0, 0x7, 0xE, 0x6, 0xD, 0x5, 0xC, 0x4, 0xB, 0x3, 0xA, 0x2, 0x9, 0x1, 0x8, 0xF]

    static func main() throws {
        var args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 4 else { fail("usage: ro_boot DISK SECTORS.dsk OUTDIR SECONDS [EVENT...]") }
        let disk = args.removeFirst(), sectors = args.removeFirst(), out = args.removeFirst()
        let seconds = Double(args.removeFirst()) ?? 10
        let dsk = [UInt8](try Data(contentsOf: URL(fileURLWithPath: sectors)))
        let m = Apple2Machine(model: .apple2e, rom: nil, diskROM: nil)
        m.disk.insert(try DiskImage(name: (disk as NSString).lastPathComponent,
                                    data: [UInt8](try Data(contentsOf: URL(fileURLWithPath: disk)))), drive: 0)
        let cpu = m.cpu
        func sector(_ p: Int) -> ArraySlice<UInt8> { dsk[dosOrder[p & 15] * 256 ..< dosOrder[p & 15] * 256 + 256] }
        // $C600: the boot ROM reads track 0's physical sector 0 to $0800 and
        // jumps to $0801 with X = slot × 16 ($3D the next sector, $26/$27 the
        // next page).  (Its seek to track 0: the head starts there.)
        m.addHook(at: 0xC600) { m in
            m.cpu.mem.replaceSubrange(0x0800 ..< 0x0900, with: sector(0))
            for (a, v) in [(0x26, 0x00), (0x27, 0x09), (0x3D, 0x01), (0x2B, 0x60), (0x41, 0x00)] { m.cpu.mem[a] = UInt8(v) }
            m.cpu.x = 0x60
            m.cpu.pc = 0x0801
            return true
        }
        // $C65C: the ROM's sector read: sector $3D of track 0 to ($26), then
        // $27 and $3D up; again while $3D < ($0800); on at $0801.
        m.addHook(at: 0xC65C) { m in
            let c = m.cpu
            repeat {
                let a = Int(c.mem[0x26]) | Int(c.mem[0x27]) << 8
                c.mem.replaceSubrange(a ..< a + 256, with: sector(Int(c.mem[0x3D])))
                c.mem[0x27] &+= 1
                c.mem[0x3D] &+= 1
            } while c.mem[0x3D] < c.mem[0x0800]
            c.x = c.mem[0x2B]
            c.pc = 0x0801
            return true
        }
        // The monitor's PREAD ($FB1E, v2.0's menu looks for a joystick): no paddle.
        m.addHook(at: 0xFB1E) { m in
            guard (0x6000 ..< 0x6300).contains(returnAddress(m.cpu)) else { return false }   // the menu's calls
            m.cpu.y = 0xFF
            m.cpu.returnFromSubroutine()
            return true
        }
        cpu.pc = 0xC600

        // Events: T:KEY (ret esc sp left right up down, or a character),
        // T:dump:NAME (memory, language card, screen), pcXXXX:NAME (dump
        // where PC first gets there).
        var timed: [(Double, String)] = []
        var atPC: [UInt16: String] = [:]
        for e in args {
            let parts = e.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { fail("event \(e)?") }
            if parts[0].hasPrefix("pc"), let pc = UInt16(parts[0].dropFirst(2), radix: 16) { atPC[pc] = parts[1] }
            else if let t = Double(parts[0]) { timed.append((t, parts[1])) }
            else { fail("event \(e)?") }
        }
        timed.sort { $0.0 < $1.0 }
        var calls: [UInt16: Int] = [:]
        func dump(_ name: String) throws {
            try Data(cpu.mem).write(to: URL(fileURLWithPath: "\(out)/\(name).bin"))
            try Data(m.languageCardRAM).write(to: URL(fileURLWithPath: "\(out)/\(name).lc"))
            if let image = m.screenImage(style: .color, rowsTwice: true),
               let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(out)/\(name).png") as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                CGImageDestinationFinalize(dest)
            }
            print(String(format: "%.2f s  PC=$%04X  dump %@ (.bin 64K, .lc 16K, .png)", time(), cpu.pc, name))
        }
        func time() -> Double { Double(cpu.cycles) / Apple2Machine.clock }
        let keys: [String: UInt8] = ["ret": 0x0D, "esc": 0x1B, "sp": 0x20, "left": 0x08, "right": 0x15, "up": 0x0B, "down": 0x0A]
        while time() < seconds {
            let pc = cpu.pc
            if let name = atPC.removeValue(forKey: pc) { try dump(name) }
            if cpu.mem[Int(pc)] == 0x20 {
                calls[UInt16(cpu.mem[Int(pc) + 1]) | UInt16(cpu.mem[Int(pc) + 2]) << 8, default: 0] += 1
            }
            do { try m.step() } catch { print("CPU stopped: \(error)"); break }
            while let (t, event) = timed.first, time() >= t {
                timed.removeFirst()
                if event.hasPrefix("dump:") { try dump(String(event.dropFirst(5))); continue }
                m.press(keys[event] ?? event.utf8.first ?? 0)
                print(String(format: "%.2f s  PC=$%04X  key %@", time(), cpu.pc, event))
            }
        }
        try dump("end")
        print("JSR targets (calls): " + calls.sorted { $0.key < $1.key }.map { String(format: "$%04X %d", $0.key, $0.value) }.joined(separator: ", "))
        print(m.screenText())
    }

    static func returnAddress(_ cpu: CPU6502) -> Int {
        let sp = Int(cpu.sp)
        return (Int(cpu.mem[0x100 + (sp + 1) & 0xFF]) | Int(cpu.mem[0x100 + (sp + 2) & 0xFF]) << 8) + 1
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        exit(2)
    }
}
