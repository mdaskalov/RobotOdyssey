import Apple2Kit
import Foundation
import MOS6502

/// Symbols every world has, as code passes them around: `\.moveDX`, `\.drawSprite`.
typealias ByteSymbol = KeyPath<GameSymbols, Byte>
typealias RoutineSymbol = KeyPath<GameSymbols, Routine>

nonisolated extension RAM where Map: GameSymbols {
    /// A sprite: its address (`RobotDrawing`).
    @inline(__always)
    subscript(dynamicMember s: KeyPath<Map, Sprite>) -> Int {
        address(s)
    }
}

nonisolated extension Array where Element == UInt8 {
    // Symbols every world has, for code that looks at a memory image (the
    // model, the viewer, the checks).

    subscript(_ s: ByteSymbol) -> UInt8 {
        get { self[GameSymbols.address(s)] }
        set { self[GameSymbols.address(s)] = newValue }
    }

    subscript(_ s: KeyPath<GameSymbols, Table>, _ i: Int) -> UInt8 {
        get { self[GameSymbols.address(s) + i] }
        set { self[GameSymbols.address(s) + i] = newValue }
    }

    subscript(_ s: KeyPath<GameSymbols, Word>) -> Int {
        let a = GameSymbols.address(s)
        return Int(self[a]) | Int(self[a + 1]) << 8
    }
}
