import Apple2Kit
import Foundation

/// The disk drive (slot 6, drive 1) with the disks the game asks for: the
/// program disk's two sides of one version and a storage disk for saved games
/// and chips.  The loader reads and writes it through RWTS (`Loader.rwts`),
/// sector by sector by track and the loader's sector number, which is a
/// page's place in its track (`DiskImage.page`), and tells the disks apart
/// by the side number in their boot sector (READ_SIDE_ID).  The program disk
/// is write-protected, as the originals are; what the game writes on the
/// storage disk stays in `storage` for the app to keep (`takeWritten`).
nonisolated final class DiskDrive {
    /// A disk by the side number in its boot sector (byte $FB, with $FC =
    /// $FB EOR $A5): the program disk's sides, 0 and 1 (side 1 and side 2 on
    /// the labels), and a storage disk, 2.  v2.0's side C: 3 here (its boot
    /// sector says 2, its storage disk $11: `init(side20:)`).
    enum Disk: Int, CaseIterable {
        case sideA, sideB, storage, sideC

        /// The disk the v2.0 loader wants (WANTED_SIDE: 0-2 the sides, $11 storage).
        init?(side20 side: UInt8) {
            switch side {
            case 0: self = .sideA
            case 1: self = .sideB
            case 2: self = .sideC
            case Loader20Symbols.storageSide: self = .storage
            default: return nil
            }
        }

        init(_ side: DiskSide) {
            switch side {
            case .a: self = .sideA
            case .b: self = .sideB
            case .c: self = .sideC
            }
        }

        var side: DiskSide? {
            switch self {
            case .sideA: .a
            case .sideB: .b
            case .sideC: .c
            case .storage: nil
            }
        }
    }

    /// The name of the storage disk the drive makes when it has none (v2.0's
    /// are another format: `storageName20`).
    static let storageName = "save.dsk"
    static let storageName20 = "save-2.0.dsk"

    /// The name of the storage disk the drive makes for `version`.
    static func storageName(for version: Version?) -> String {
        version == .v2_0 ? storageName20 : storageName
    }

    /// RWTS's return codes in the IOB.
    static let writeProtected: UInt8 = 0x10
    static let driveError: UInt8 = 0x40

    let program: DiskSet
    /// The storage disk as the game left it; nil until the loader asks for
    /// one if none was given, then a blank one (`insert`).
    private(set) var storage: (name: String, bytes: [UInt8])?
    /// The disk in the drive.
    private(set) var inserted: Disk?
    /// The storage disk changed since the last `takeWritten`.
    private var written = false

    /// `inserted` if there, else a program side that is.
    init(program: DiskSet, storage: DiskImage?, inserted: Disk) {
        self.program = program
        self.storage = storage.map { ($0.name, $0.data) }
        if !insert(inserted) {
            insert(program.sideA != nil ? .sideA : .sideB)
        }
    }

    /// Puts `disk` in the drive; a storage disk is made, blank, if there is
    /// none.  False if the disk isn't there (a side not loaded): the drive
    /// keeps its disk.
    @discardableResult
    func insert(_ disk: Disk) -> Bool {
        switch disk {
        case .sideA, .sideB, .sideC:
            guard let side = disk.side, program.disk(side) != nil else { return false }
        case .storage:
            if storage == nil {
                if program.version == .v2_0 {
                    guard let side = program.sideA else { return false }
                    storage = (DiskDrive.storageName20, DiskDrive.blankStorage20(from: side))
                } else {
                    guard let side = program.sideA ?? program.sideB else { return false }
                    storage = (DiskDrive.storageName, DiskDrive.blankStorage(from: side))
                }
            }
        }
        inserted = disk
        return true
    }

    /// The name of `disk`'s image, nil if it isn't there.
    func name(of disk: Disk) -> String? {
        switch disk {
        case .sideA: program.sideA?.name
        case .sideB: program.sideB?.name
        case .sideC: program.sideC?.name
        case .storage: storage?.name
        }
    }

    /// The whole of the disk in the drive, in DOS order (as a .dsk).
    private var image: [UInt8]? {
        switch inserted {
        case .sideA: program.sideA?.data
        case .sideB: program.sideB?.data
        case .sideC: program.sideC?.data
        case .storage: storage?.bytes
        case nil: nil
        }
    }

    /// Track 0 of the disk in the drive, its 16 sectors in DOS order, as boot
    /// stage 1 reads them.
    var trackZero: [UInt8]? {
        image.map { Array($0[0 ..< 16 * 256]) }
    }

    // MARK: RWTS

    /// A sector of the disk in the drive; nil: no disk.
    func read(track: Int, sector: Int) -> [UInt8]? {
        guard let image else { return nil }
        let offset = DiskImage.offset(page: track * 16 + sector)
        return Array(image[offset ..< offset + 256])
    }

    /// Writes a sector; RWTS's return code (0: written).
    func write(track: Int, sector: Int, bytes: [UInt8]) -> UInt8 {
        guard inserted == .storage, storage != nil else { return inserted == nil ? DiskDrive.driveError : DiskDrive.writeProtected }
        let offset = DiskImage.offset(page: track * 16 + sector)
        storage!.bytes.replaceSubrange(offset ..< offset + 256, with: bytes)
        written = true
        return 0
    }

    /// Formats the disk: the storage disk, all sectors zero (the loader's
    /// NEW_STORAGE_DISK asks for a blank disk and warns that it will be erased;
    /// the app's blank disk is its storage disk).
    func format() -> UInt8 {
        guard insert(.storage) else { return DiskDrive.driveError }
        storage!.bytes = [UInt8](repeating: 0, count: DiskImage.size)
        written = true
        return 0
    }

    // MARK: v2.0's blocks

    /// Block `n` (512 bytes) of the disk in the drive; nil: no disk, or no such block.
    func read(block n: Int) -> [UInt8]? {
        guard let image, n < DiskImage.blocks else { return nil }
        return DiskImage.offsets(block: n).flatMap { image[$0 ..< $0 + 256] }
    }

    /// Writes block `n`; the ProDOS driver's error (0: written, $27 I/O
    /// error, $2B write-protected, $2F no disk).
    func write(block n: Int, bytes: [UInt8]) -> UInt8 {
        guard inserted != nil else { return 0x2F }
        guard inserted == .storage, storage != nil else { return 0x2B }
        guard n < DiskImage.blocks, bytes.count == 512 else { return 0x27 }
        for (k, offset) in DiskImage.offsets(block: n).enumerated() {
            storage!.bytes.replaceSubrange(offset ..< offset + 256, with: bytes[k * 256 ..< k * 256 + 256])
        }
        written = true
        return 0
    }

    /// The storage disk if the game wrote on it since the last call.
    func takeWritten() -> DiskImage? {
        guard written, let storage else { return nil }
        written = false
        return try? DiskImage(name: storage.name, bytes: storage.bytes)
    }

    /// A storage disk as the loader makes one (NEW_STORAGE_DISK): formatted,
    /// all zero, with its boot sector, STORAGE_BOOT (the program disk's track
    /// 0 sector 6, with side number 2), and empty game and chip directories
    /// (pages 32 and 33 of spaces).
    static func blankStorage(from program: DiskImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: DiskImage.size)
        bytes.replaceSubrange(0 ..< 256, with: program.data[6 * 256 ..< 7 * 256])
        for page in [32, 33] {
            let offset = DiskImage.offset(page: page)
            bytes.replaceSubrange(offset ..< offset + 256, with: repeatElement(0xA0, count: 256))
        }
        return bytes
    }

    /// A v2.0 storage disk as its loader makes one (NEW_STORAGE_DISK
    /// $4EAF): formatted, all zero, and blocks 0-2 ($5A00-$5FFF): spaces
    /// with STORAGE_BOOT ($4F1C-$4FCA, side $11) at the start.
    static func blankStorage20(from sideA: DiskImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: DiskImage.size)
        var blocks = [UInt8](repeating: 0xA0, count: 0x600)
        let loader = sideA.read(block: Loader20Symbols.loader.block, length: Loader20Symbols.loader.length)
        let boot = Loader20Symbols.address(\.storageBoot) - Loader20Symbols.loader.address
        blocks.replaceSubrange(0 ..< 0xAF, with: loader[boot ..< boot + 0xAF])
        for n in 0 ..< 3 {
            for (k, offset) in DiskImage.offsets(block: n).enumerated() {
                bytes.replaceSubrange(offset ..< offset + 256, with: blocks[n * 512 + k * 256 ..< n * 512 + k * 256 + 256])
            }
        }
        return bytes
    }
}
