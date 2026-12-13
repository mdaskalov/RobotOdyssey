// The app's symbol maps (RobotOdyssey/Symbols) as Mariani/AppleWin symbol
// files, and the fingerprints of their routines on the disks.
//
// Build and run with ro_symbols.sh (compiles this file together with the
// app's sources):
//
//   ./ro_symbols.sh [OUTDIR]            write the .sym files (default: this folder)
//   ./ro_symbols.sh --code DISK.dsk...  every routine with code in the map, in
//                                       every world on the disks: the MD5 of its
//                                       ranges there and whether it matches
//
// To map a newly ported routine: give it its code ranges with md5 "" in
// GameSymbols, run --code on the disks of both versions and copy the MD5s.
import Apple2Kit
import Foundation

@main
struct SymbolTool {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--code" {
            try printCode(disks: Array(args.dropFirst()))
        } else {
            try writeSymbolFiles(to: URL(fileURLWithPath: args.first ?? "."))
        }
    }

    // MARK: .sym files

    /// Each file (Apple2Kit's `SymbolFile`): the symbols of an engine in a
    /// version, a world's own with its engine's (Level 1's `L1_`, the
    /// Innovation Lab's `IL_`); the loader's.
    static func writeSymbolFiles(to dir: URL) throws {
        let levels = Variant(engine: .levels, version: .v1_1)
        let level1 = (Level1Symbols.named, "L1_"), lab = (InnovationLab20Symbols.named, "IL_")
        let files: [(String, String, Variant, ([NamedSymbol], String)?)] = [
            ("RobotOdyssey.sym", "game symbols, the Robotropolis levels v1.1", levels, level1),
            ("RobotOdyssey_v1.0.sym", "game symbols, the Robotropolis levels v1.0", Variant(engine: .levels, version: .v1_0), level1),
            ("RobotOdysseyKit.sym", "game symbols, Robot Anatomy and Toolkit", Variant(engine: .kit, version: .v1_1), nil),
            ("RobotOdysseyLab.sym", "game symbols, the Innovation Lab and its tutorial", Variant(engine: .lab, version: .v1_1), nil),
            ("RobotOdyssey_v2.0.sym", "game symbols, the Robotropolis levels v2.0", Variant(engine: .levels, version: .v2_0), nil),
            ("RobotOdysseyKit_v2.0.sym", "game symbols, the training worlds v2.0", Variant(engine: .kit, version: .v2_0), nil),
            ("RobotOdysseyLab_v2.0.sym", "game symbols, the Innovation Lab and Chip Design v2.0", Variant(engine: .lab, version: .v2_0), lab),
            ("RobotOdysseyPreview_v2.0.sym", "game symbols, Robotropolis Preview v2.0", Variant(engine: .preview, version: .v2_0), nil),
        ]
        for (name, title, variant, world) in files {
            var file = SymbolFile(comments: comments(title))
            file.add(variant.symbols.named)
            if let (named, prefix) = world { file.add(named, prefix: prefix) }
            try write(file, name, to: dir)
        }
        let loader = SymbolFile(LoaderSymbols.map, comments: comments("boot/menu loader symbols, v1.0 and v1.1"))
        try write(loader, "RobotOdysseyLoader.sym", to: dir)
        let loader20 = SymbolFile(Loader20Symbols.map, comments: comments("boot/menu loader symbols, v2.0"))
        try write(loader20, "RobotOdysseyLoader_v2.0.sym", to: dir)
    }

    static func comments(_ title: String) -> [String] {
        ["Robot Odyssey \(title)",
         "Robot Odyssey I (Apple II) - written by Data/ro_symbols.sh from RobotOdyssey/Symbols",
         "Names ending in _Q are guesses; L1_ names apply to Level 1 code only."]
    }

    static func write(_ file: SymbolFile, _ name: String, to dir: URL) throws {
        try file.write(to: dir.appendingPathComponent(name))
        print("\(name): \(file.symbols.count) symbols")
    }

    // MARK: fingerprints

    static func printCode(disks paths: [String]) throws {
        var sets: [String: DiskSet] = [:]
        for p in paths {
            let d = try DiskSectors(name: (p as NSString).lastPathComponent, data: Data(contentsOf: URL(fileURLWithPath: p)))
            guard case .programSide(let side, let version) = d.role else { continue }
            var set = sets[version?.rawValue ?? "1.x"] ?? DiskSet(version: version)
            switch side {
            case .a: set.sideA = d
            case .b: set.sideB = d
            case .c: set.sideC = d
            }
            sets[set.versionName] = set
        }
        for (_, set) in sets.sorted(by: { $0.key < $1.key }) {
            guard let version = set.version else {
                print("\(set.title): version not recognized")
                continue
            }
            // Per variant, each routine's digest and the worlds that have it.
            var found: [Variant: [String: [String: [String]]]] = [:]
            for world in WorldBuilder(disks: set).buildAll().worlds {
                let v = Variant(engine: world.engine, version: version)
                for (name, symbol) in v.symbols.named {
                    guard let routine = symbol as? Routine, let code = routine.code else { continue }
                    found[v, default: [:]][name, default: [:]][code.digest(world.mem), default: []].append(world.name)
                }
            }
            for (v, routines) in found.sorted(by: { $0.key.description < $1.key.description }) {
                print("\(set.title), \(v):")
                for (name, digests) in routines.sorted(by: { $0.key < $1.key }) {
                    let routine = v.symbols.named.first { $0.name == name }!.symbol as! Routine
                    let code = routine.code!
                    let ranges = code.ranges.map { String(format: "$%04X-$%04X", $0.lowerBound, $0.upperBound - 1) }
                    for (digest, worlds) in digests.sorted(by: { $0.key < $1.key }) {
                        let status = code.md5.isEmpty ? "new" : (digest == code.md5 ? "ok" : "DIFFERS")
                        let which = digests.count > 1 ? "  (\(worlds.joined(separator: ", ")))" : ""
                        print("  \(name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(ranges.joined(separator: " "))  \(digest)  \(status)\(which)")
                    }
                }
            }
        }
    }
}
