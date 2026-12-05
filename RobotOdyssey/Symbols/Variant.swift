import Apple2Kit
import Foundation

/// The engine a world runs: the engine files the loader loads with it
/// (`GameCatalog`, v2.0: `Catalog20`).  The three are the same code,
/// assembled with their variables, tables and sprites in other places;
/// engine main ($9500-$B7D6) is one file for all of them, in every version
/// (Docs/Symbols.md).
nonisolated enum EngineBuild: Int, CaseIterable {
    /// The Robotropolis levels 1-5 (side A).
    case levels
    /// Robot Anatomy and Toolkit (side B; v2.0: the training worlds of side C).
    case kit
    /// The Innovation Lab and its tutorial (side B; v2.0: the Lab and Chip Design).
    case lab
    /// Robotropolis Preview (v2.0 only, side B): the kit's cut down, run by
    /// a demo engine of its own (`Preview20Symbols`).
    case preview
}

/// The program disks' version, as the loader's file table tells
/// (`LoaderSymbols`, `Loader20Symbols`).
nonisolated enum Version: String, CaseIterable {
    case v1_0 = "1.0", v1_1 = "1.1", v2_0 = "2.0"

    /// Version 1.x: two sides, the track loader (`LoaderSymbols`); 2.0 has
    /// three sides and a block loader (`Loader20Symbols`).
    var isV1: Bool { self != .v2_0 }
}

/// What a world's symbols' addresses depend on: its engine and the disks'
/// version.  Each has its symbol map (`symbols`): the engine's class, made
/// for the version.
nonisolated struct Variant: Hashable, CustomStringConvertible {
    let engine: EngineBuild
    let version: Version

    /// Every engine in every version it comes in: the Preview's in 2.0 only.
    static var all: [Variant] {
        EngineBuild.allCases.flatMap { e in
            Version.allCases.filter { e != .preview || $0 == .v2_0 }.map { Variant(engine: e, version: $0) }
        }
    }

    /// The symbols of a world of this engine and version: `GameSymbols` with
    /// the engine's own (`LevelsSymbols`, `KitSymbols`, `LabSymbols`; v2.0's
    /// `Levels20Symbols`, `Kit20Symbols`, `Lab20Symbols`, `Preview20Symbols`;
    /// the Preview's in 1.x too, where it doesn't come).
    var symbols: any EngineSymbols {
        Variant.maps[engine.rawValue * Version.allCases.count + version.index]
    }

    /// Each variant's map, made once: by engine, then by version.
    private static let maps: [any EngineSymbols] = EngineBuild.allCases.flatMap { engine in
        Version.allCases.map { version -> any EngineSymbols in
            switch (engine, version) {
            case (.preview, _): preview
            case (.levels, .v2_0): Levels20Symbols()
            case (.kit, .v2_0): Kit20Symbols()
            case (.lab, .v2_0): Lab20Symbols()
            case (.levels, _): LevelsSymbols(version)
            case (.kit, _): KitSymbols(version)
            case (.lab, _): LabSymbols(version)
            }
        }
    }
    private static let preview = Preview20Symbols()

    var description: String { "\(engine) v\(version.rawValue)" }
}

nonisolated private extension Version {
    /// Its place in `allCases`.
    var index: Int {
        switch self {
        case .v1_0: 0
        case .v1_1: 1
        case .v2_0: 2
        }
    }
}

/// Sprite data: 16 rows from the address, row 0 at the bottom (or several
/// sprites in a row).  The game's own kind of symbol, beside Apple2Kit's
/// `Byte`, `Word`, `Table` and `Routine`.
nonisolated struct Sprite: Symbol {
    let address: Int
    let guess: Bool
}
