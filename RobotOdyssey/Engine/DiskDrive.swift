import Apple2Kit
import Foundation

/// The disk drive (slot 6, drive 1) with the disks the game asks for: the
/// program disk's sides of the running version and storage disks for saved
/// games and chips – every disk open in the app is on its shelf, and where
/// the loader waits for a disk it takes the one asked for (`insert`).  The loader reads and writes it through RWTS (`Loader.rwts`),
/// sector by sector by track and the loader's sector number, which is a
/// page's place in its track (`DiskSectors.page`), and tells the disks apart
/// by the side number in their boot sector (READ_SIDE_ID).  The program disk
/// is write-protected, as the originals are; what the game writes on the
/// storage disks stays on the shelf for the app to keep (`takeWritten`).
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

    /// A disk the drive can take: an open program disk side or storage disk.
    struct Item {
        let disk: Disk
        /// A program side's version (nil: not recognized, or a storage disk).
        let version: Version?
        /// The disk (any image the kit reads), with what the game wrote on it.
        var sectors: DiskSectors
        var name: String { sectors.name }
        /// v2.0's format (its loader reads blocks; v1.x's tracks).
        let isV20: Bool
        /// Changed since the last `takeWritten`.
        var written = false
    }

    /// All the disks open in the app, the running version's sides first; the
    /// drive's place in it is `shelf`'s index (`insertedIndex`).
    private(set) var shelf: [Item] = []
    /// The program disk the game runs with: the version of the program side
    /// last in the drive (the loader boots from it).
    private(set) var program: DiskSet
    /// The index in `shelf` of the disk in the drive.
    private(set) var insertedIndex: Int?
    /// The storage disk the loader gets when it asks for one: the last one
    /// in the drive, at first the one given.
    private var storageIndex: Int?

    /// The disk in the drive.
    var inserted: Disk? { insertedIndex.map { shelf[$0].disk } }

    /// `program`'s family: v2.0 or v1.x (the loader's natives are the family's).
    var isV20: Bool { program.version == .v2_0 }

    /// `inserted` if there, else a program side that is.  `others`: the
    /// other disks open (other versions' sides, storage disks), on the shelf
    /// for the loader's prompts and the app's Drive menu.
    init(program: DiskSet, storage: DiskSectors?, others: [DiskSectors] = [], inserted: Disk) {
        self.program = program
        let v20 = program.version == .v2_0
        var seen = Set<String>()
        func add(_ d: DiskSectors, _ disk: Disk, _ version: Version?, _ isV20: Bool) {
            guard seen.insert(d.md5).inserted else { return }
            shelf.append(Item(disk: disk, version: version, sectors: d, isV20: isV20))
        }
        for side in program.sides {
            if let d = program.disk(side) { add(d, Disk(side), program.version, v20) }
        }
        if let storage {
            add(storage, .storage, nil, v20)
            storageIndex = shelf.indices.last
        }
        for d in others {
            switch d.role {
            case .programSide(let side, let version): add(d, Disk(side), version, version == .v2_0)
            case .storage: add(d, .storage, nil, false)
            case .storage20: add(d, .storage, nil, true)
            case .unknown: break
            }
        }
        if !insert(inserted) {
            insert(program.sideA != nil ? .sideA : .sideB)
        }
    }

    /// Puts `disk` in the drive, as the loader asks for it: a program side
    /// of the running version, else of another version of its family (v1.0
    /// and v1.1 – the loader boots from it, the game goes on in that
    /// version); the storage disk last used, made blank if there is none.
    /// False if the disk isn't there: the drive keeps its disk.
    @discardableResult
    func insert(_ disk: Disk) -> Bool {
        if disk == .storage {
            if let i = storageIndex { return insert(at: i) }
            let ofFamily = shelf.indices.filter { shelf[$0].disk == .storage && shelf[$0].isV20 == isV20 }
            if let i = ofFamily.first(where: { shelf[$0].name.lowercased() == DiskDrive.storageName(for: program.version) }) ?? ofFamily.first {
                return insert(at: i)
            }
            guard let blank = isV20 ? program.sideA.map(DiskDrive.blankStorage20) : (program.sideA ?? program.sideB).map(DiskDrive.blankStorage),
                  let sectors = try? DiskSectors(name: DiskDrive.storageName(for: program.version), data: blank)
            else { return false }
            shelf.append(Item(disk: .storage, version: nil, sectors: sectors, isV20: isV20))
            return insert(at: shelf.count - 1)
        }
        let sides = shelf.indices.filter { shelf[$0].disk == disk && shelf[$0].isV20 == isV20 }
        guard let i = sides.first(where: { shelf[$0].version == program.version }) ?? sides.first else { return false }
        return insert(at: i)
    }

    /// Puts the shelf's disk `i` in the drive (the app's Drive menu).  A
    /// program side of another version: the game goes on in that version
    /// once the loader boots from it.  False for a disk of the other
    /// family (v2.0's on v1.x's loader or the other way): it can't read it.
    @discardableResult
    func insert(at i: Int) -> Bool {
        guard shelf.indices.contains(i), shelf[i].isV20 == isV20 else { return false }
        let item = shelf[i]
        if item.disk == .storage {
            storageIndex = i
        } else if item.version != program.version, item.version != nil {
            var set = DiskSet(version: item.version)
            for d in shelf where d.disk != .storage && d.version == item.version {
                guard let side = d.disk.side, set.disk(side) == nil else { continue }
                switch side {
                case .a: set.sideA = d.sectors
                case .b: set.sideB = d.sectors
                case .c: set.sideC = d.sectors
                }
            }
            program = set
        }
        insertedIndex = i
        return true
    }

    /// The disks the drive can take (`insert(at:)`), by shelf index.
    var choices: [(index: Int, item: Item)] {
        shelf.indices.filter { shelf[$0].isV20 == isV20 }.map { ($0, shelf[$0]) }
    }

    /// The disk in the drive.
    private var image: DiskSectors? {
        insertedIndex.map { shelf[$0].sectors }
    }

    /// Track 0 of the disk in the drive, its 16 sectors in DOS order, as boot
    /// stage 1 reads them.
    var trackZero: [UInt8]? {
        image.map { Array($0.data[0 ..< 16 * 256]) }
    }

    // MARK: RWTS

    /// A sector of the disk in the drive; nil: no disk.
    func read(track: Int, sector: Int) -> [UInt8]? {
        image.map { Array($0.page(track * 16 + sector)) }
    }

    /// Writes a sector; RWTS's return code (0: written).
    func write(track: Int, sector: Int, bytes: [UInt8]) -> UInt8 {
        guard let i = insertedIndex else { return DiskDrive.driveError }
        guard shelf[i].disk == .storage, !shelf[i].sectors.isWriteProtected else { return DiskDrive.writeProtected }
        guard shelf[i].sectors.write(bytes, page: track * 16 + sector) else { return DiskDrive.driveError }
        shelf[i].written = true
        return 0
    }

    /// Formats the disk: the storage disk, all sectors zero (the loader's
    /// NEW_STORAGE_DISK asks for a blank disk and warns that it will be erased;
    /// the app's blank disk is its storage disk).
    func format() -> UInt8 {
        if inserted != .storage, !insert(.storage) { return DiskDrive.driveError }
        guard let i = insertedIndex, !shelf[i].sectors.isWriteProtected else { return DiskDrive.driveError }
        let zeros = [UInt8](repeating: 0, count: DiskSectors.sectorSize)
        for track in 0 ..< DiskSectors.tracks {
            for physical in 0 ..< DiskSectors.sectorsPerTrack where shelf[i].sectors.sector(track: track, physical: physical) != zeros[...] {
                shelf[i].sectors.write(zeros, track: track, physical: physical)
            }
        }
        shelf[i].written = true
        return 0
    }

    // MARK: v2.0's blocks

    /// Block `n` (512 bytes) of the disk in the drive; nil: no disk, or no such block.
    func read(block n: Int) -> [UInt8]? {
        guard let image, n < DiskSectors.blocks else { return nil }
        return image.block(n)
    }

    /// Writes block `n`; the ProDOS driver's error (0: written, $27 I/O
    /// error, $2B write-protected, $2F no disk).
    func write(block n: Int, bytes: [UInt8]) -> UInt8 {
        guard let i = insertedIndex else { return 0x2F }
        guard shelf[i].disk == .storage, !shelf[i].sectors.isWriteProtected else { return 0x2B }
        guard n < DiskSectors.blocks, bytes.count == 512 else { return 0x27 }
        let written = shelf[i].sectors.write(block: n, bytes)
        shelf[i].written = true
        return written ? 0 : 0x27
    }

    /// The storage disks the game wrote on since the last call.
    func takeWritten() -> [DiskSectors] {
        shelf.indices.compactMap { i in
            guard shelf[i].written else { return nil }
            shelf[i].written = false
            return shelf[i].sectors
        }
    }

    /// A storage disk as the loader makes one (NEW_STORAGE_DISK): formatted,
    /// all zero, with its boot sector, STORAGE_BOOT (the program disk's track
    /// 0 sector 6, with side number 2), and empty game and chip directories
    /// (pages 32 and 33 of spaces).
    static func blankStorage(from program: DiskSectors) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: DiskSectors.size)
        bytes.replaceSubrange(0 ..< 256, with: program.data[6 * 256 ..< 7 * 256])     // DOS order: sector 6
        for page in [32, 33] {
            let offset = DiskSectors.offset(page: page)
            bytes.replaceSubrange(offset ..< offset + 256, with: repeatElement(0xA0, count: 256))
        }
        return bytes
    }

    /// A v2.0 storage disk as its loader makes one (NEW_STORAGE_DISK
    /// $4EAF): formatted, all zero, and blocks 0-2 ($5A00-$5FFF): spaces
    /// with STORAGE_BOOT ($4F1C-$4FCA, side $11) at the start.
    static func blankStorage20(from sideA: DiskSectors) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: DiskSectors.size)
        var blocks = [UInt8](repeating: 0xA0, count: 0x600)
        let loader = sideA.read(block: Loader20Symbols.loader.block, length: Loader20Symbols.loader.length)
        let boot = Loader20Symbols.address(\.storageBoot) - Loader20Symbols.loader.address
        blocks.replaceSubrange(0 ..< 0xAF, with: loader[boot ..< boot + 0xAF])
        for n in 0 ..< 3 {
            for (k, offset) in DiskSectors.offsets(block: n).enumerated() {
                bytes.replaceSubrange(offset ..< offset + 256, with: blocks[n * 512 + k * 256 ..< n * 512 + k * 256 + 256])
            }
        }
        return bytes
    }
}
