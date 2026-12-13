import Apple2Kit
import CryptoKit
import Foundation

/// The game's disks are the kit's `DiskSectors`: any image the kit reads
/// (.dsk/.do/.po, .nib, .woz), by track and physical sector; v2.0's loader
/// reads them by ProDOS block (`read(block:length:)`).
///
/// v1.x's loader doesn't use DOS: it reads whole tracks and puts the k-th
/// 256-byte page of a track at consecutive memory pages, its sector k being
/// physical sector `pageSectors[k]` (a 2:1 interleave).  We address the
/// disk by "page" = track * 16 + k, matching the game's own loader table.
nonisolated extension DiskSectors {
    /// The physical sector of the loader's sector k (a page's place in its track).
    static let pageSectors = [0x0, 0x3, 0x5, 0x7, 0x9, 0xB, 0xD, 0xF, 0x2, 0x4, 0x6, 0x8, 0xA, 0xC, 0xE, 0x1]

    init(name: String, data: Data) throws {
        try self.init(name: name, data: [UInt8](data))
    }

    /// Where page `n` is in `data`: track n / 16, the loader's sector n % 16.
    static func offset(page n: Int) -> Int {
        offset(track: n / 16, physical: pageSectors[n % 16])
    }

    func page(_ n: Int) -> ArraySlice<UInt8> {
        sector(track: n / 16, physical: DiskSectors.pageSectors[n % 16])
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

    /// Writes page `n`; false if the disk refuses (`write(_:track:physical:)`).
    @discardableResult
    mutating func write(_ bytes: [UInt8], page n: Int) -> Bool {
        write(bytes, track: n / 16, physical: DiskSectors.pageSectors[n % 16])
    }

    /// Physical sector `sector` of track 0, as the boot ROM reads it.
    func bootSector(_ sector: Int) -> ArraySlice<UInt8> {
        self.sector(track: 0, physical: sector & 15)
    }

    /// The disk's sectors' MD5, whatever its image's format: a disk open
    /// twice (as .dsk and .woz too) is one disk.
    var md5: String { DiskSectors.md5(data) }

    static func md5<D: DataProtocol>(_ data: D) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

nonisolated enum DiskError: LocalizedError {
    case missingSide(String)
    case exitCodeNotFound(String)

    var errorDescription: String? {
        switch self {
        case .missingSide(let s): "Side \(s) of the program disk is needed."
        case .exitCodeNotFound(let w): "Could not find the exit code of \(w)."
        }
    }
}
