import Foundation
import CryptoKit

/// A 140K Apple II disk image (.dsk / .do, DOS 3.3 sector order).
///
/// Robot Odyssey does not use DOS; its loader reads whole tracks and puts the
/// k-th 256-byte page of a track at consecutive memory pages.  We address the
/// disk by "page" = track * 16 + k, matching the game's own loader table.
nonisolated struct DiskImage {
    static let size = 35 * 16 * 256

    /// .dsk sector holding the k-th page of a track, as read by the game's loader.
    static let trackPageOrder = [0x0, 0x6, 0x5, 0x4, 0x3, 0x2, 0x1, 0xF, 0xE, 0xD, 0xC, 0xB, 0xA, 0x9, 0x8, 0x7]

    let name: String
    let data: [UInt8]
    let md5: String

    init(name: String, data: Data) throws {
        try self.init(name: name, bytes: [UInt8](data))
    }

    init(name: String, bytes: [UInt8]) throws {
        guard bytes.count == DiskImage.size else { throw DiskError.notADiskImage(name) }
        self.name = name
        data = bytes
        md5 = DiskImage.md5(bytes)
    }

    static func md5<D: DataProtocol>(_ data: D) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Where page `n` is in the image: track n / 16, the loader's sector n % 16.
    static func offset(page n: Int) -> Int {
        n / 16 * 4096 + trackPageOrder[n % 16] * 256
    }

    /// Physical sector → the image's sector (DOS order).
    static let dosOrder = [0x0, 0x7, 0xE, 0x6, 0xD, 0x5, 0xC, 0x4, 0xB, 0x3, 0xA, 0x2, 0x9, 0x1, 0x8, 0xF]

    /// v2.0's loader reads 512-byte ProDOS blocks: block n is track n / 8,
    /// two physical sectors by n % 8 (Docs/DiskLayout.md, *Version 2.0*).
    static let blockSectors = [(0x0, 0x2), (0x4, 0x6), (0x8, 0xA), (0xC, 0xE), (0x1, 0x3), (0x5, 0x7), (0x9, 0xB), (0xD, 0xF)]
    static let blocks = 35 * 8

    /// Where block `n`'s two halves are in the image.
    static func offsets(block n: Int) -> [Int] {
        let (a, b) = blockSectors[n % 8]
        return [a, b].map { n / 8 * 4096 + dosOrder[$0] * 256 }
    }

    /// Physical sector `sector` of track 0, as the boot ROM reads it.
    func bootSector(_ sector: Int) -> ArraySlice<UInt8> {
        let offset = DiskImage.dosOrder[sector & 15] * 256
        return data[offset ..< offset + 256]
    }

    /// `length` bytes from block `first` on, as v2.0's loader loads a file.
    func read(block first: Int, length: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(length + 512)
        var n = first
        while out.count < length {
            for offset in DiskImage.offsets(block: n) { out += data[offset ..< offset + 256] }
            n += 1
        }
        return Array(out.prefix(length))
    }

    func page(_ n: Int) -> ArraySlice<UInt8> {
        let offset = DiskImage.offset(page: n)
        return data[offset ..< offset + 256]
    }

    /// `length` bytes starting at page `first`.
    func read(page first: Int, length: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(length)
        var p = first
        while out.count < length {
            out += page(p).prefix(length - out.count)
            p += 1
        }
        return out
    }
}

nonisolated enum DiskError: LocalizedError {
    case notADiskImage(String)
    case missingSide(String)
    case exitCodeNotFound(String)

    var errorDescription: String? {
        switch self {
        case .notADiskImage(let n): "\(n) is not a 140K Apple II disk image."
        case .missingSide(let s): "Side \(s) of the program disk is needed."
        case .exitCodeNotFound(let w): "Could not find the exit code of \(w)."
        }
    }
}
