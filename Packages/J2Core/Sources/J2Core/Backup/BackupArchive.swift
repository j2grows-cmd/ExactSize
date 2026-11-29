import Foundation

/// CRC-32 (IEEE 802.3), used to detect corrupted or truncated backup entries.
public struct CRC32: Sendable {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    public private(set) var value: UInt32 = 0xFFFF_FFFF

    public init() {}

    public mutating func update(_ data: Data) {
        var c = value
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer { c = Self.table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        value = c
    }

    public var checksum: UInt32 { value ^ 0xFFFF_FFFF }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc = CRC32()
        crc.update(data)
        return crc.checksum
    }
}

public enum BackupArchiveError: Error, Equatable, Sendable, LocalizedError {
    case notABackup
    case unsupportedFormatVersion(UInt16)
    case truncated
    case checksumMismatch(entry: String)
    case missingEntry(String)
    case invalidEntryName
    case duplicateEntry(String)
    case writeFailed(String)
    case entryTooLarge(String)
    case archiveFinished

    public var errorDescription: String? {
        switch self {
        case .notABackup: return "This file isn't a backup made by this app."
        case .unsupportedFormatVersion(let v): return "This backup was made by a newer version of the app (format \(v)). Update the app and try again."
        case .truncated: return "The backup file is incomplete. It may have been interrupted while it was being created or copied."
        case .checksumMismatch(let entry): return "Part of the backup is damaged (\(entry))."
        case .missingEntry(let entry): return "The backup is missing required data (\(entry))."
        case .invalidEntryName: return "The backup contains an invalid entry."
        case .duplicateEntry(let entry): return "The backup contains a duplicate entry (\(entry))."
        case .writeFailed(let reason): return "The backup couldn't be written: \(reason)"
        case .entryTooLarge(let entry): return "The backup contains an entry that is too large to restore safely (\(entry))."
        case .archiveFinished: return "The backup has already been finalised."
        }
    }
}

/// Simple, streaming, append-only container for backups.
///
/// ```
/// header : "J2BK" | formatVersion u16 | reserved u16
/// entry  : 0x45 | nameLength u16 | name utf8 | dataLength u64 | crc32 u32 | data
/// footer : 0x5A | entryCount u32 | "KBJ2"
/// ```
/// All integers are big-endian. The footer is written last, so its absence
/// reliably identifies a backup that was interrupted while being written or copied.
public enum BackupArchiveFormat {
    /// Container signature. Apps may keep this generic value; the payload
    /// (manifest, snapshot JSON) identifies the app.
    public static let magic = Data("J2BK".utf8)
    public static let footerMagic = Data("KBJ2".utf8)
    public static let currentVersion: UInt16 = 1
    static let entryMarker: UInt8 = 0x45
    static let footerMarker: UInt8 = 0x5A
    static let maxNameLength = 512
    /// Largest single entry a reader will load into memory. Backups are
    /// untrusted input; this prevents a crafted file from exhausting memory.
    /// Photos are at most ~2 MB after import processing and `data.json` for a
    /// very large history is a few tens of MB, so this leaves wide headroom.
    public static let maxEntrySize: UInt64 = 256 * 1024 * 1024
}

public final class BackupArchiveWriter {
    private let handle: FileHandle
    private var names = Set<String>()
    private var finished = false
    public let url: URL

    public init(url: URL) throws {
        self.url = url
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        guard fm.createFile(atPath: url.path, contents: nil) else {
            throw BackupArchiveError.writeFailed("Couldn't create the file.")
        }
        handle = try FileHandle(forWritingTo: url)
        var header = BackupArchiveFormat.magic
        header.appendBigEndian(BackupArchiveFormat.currentVersion)
        header.appendBigEndian(UInt16(0))
        try write(header)
    }

    deinit {
        try? handle.close()
    }

    private func write(_ data: Data) throws {
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw BackupArchiveError.writeFailed(error.localizedDescription)
        }
    }

    public func add(name: String, data: Data) throws {
        guard !finished else { throw BackupArchiveError.archiveFinished }
        let nameData = Data(name.utf8)
        guard !name.isEmpty, nameData.count <= BackupArchiveFormat.maxNameLength, !name.contains("..") else {
            throw BackupArchiveError.invalidEntryName
        }
        guard names.insert(name).inserted else { throw BackupArchiveError.duplicateEntry(name) }
        var header = Data([BackupArchiveFormat.entryMarker])
        header.appendBigEndian(UInt16(nameData.count))
        header.append(nameData)
        header.appendBigEndian(UInt64(data.count))
        header.appendBigEndian(CRC32.checksum(data))
        try write(header)
        try write(data)
    }

    public func finish() throws {
        guard !finished else { return }
        var footer = Data([BackupArchiveFormat.footerMarker])
        footer.appendBigEndian(UInt32(names.count))
        footer.append(BackupArchiveFormat.footerMagic)
        try write(footer)
        do {
            try handle.synchronize()
            try handle.close()
        } catch {
            throw BackupArchiveError.writeFailed(error.localizedDescription)
        }
        finished = true
    }

    public var entryCount: Int { names.count }
}

public final class BackupArchiveReader {
    public struct Entry: Equatable, Sendable {
        public var name: String
        public var offset: UInt64
        public var length: UInt64
        public var crc: UInt32
    }

    public let formatVersion: UInt16
    public private(set) var entries: [String: Entry] = [:]
    public private(set) var orderedNames: [String] = []
    private let handle: FileHandle

    public init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        let fileSize = try handle.seekToEnd()
        try handle.seek(toOffset: 0)

        let header = try handle.read(upToCount: 8) ?? Data()
        guard header.count == 8, header.prefix(4) == BackupArchiveFormat.magic else {
            throw BackupArchiveError.notABackup
        }
        formatVersion = header.readBigEndian(UInt16.self, at: 4)
        guard formatVersion <= BackupArchiveFormat.currentVersion, formatVersion >= 1 else {
            throw BackupArchiveError.unsupportedFormatVersion(formatVersion)
        }

        var offset: UInt64 = 8
        var sawFooter = false
        while offset < fileSize {
            guard let marker = try handle.read(upToCount: 1), marker.count == 1 else { throw BackupArchiveError.truncated }
            offset += 1
            if marker[marker.startIndex] == BackupArchiveFormat.footerMarker {
                guard let footer = try handle.read(upToCount: 8), footer.count == 8 else { throw BackupArchiveError.truncated }
                let count = footer.readBigEndian(UInt32.self, at: 0)
                guard footer.suffix(4) == BackupArchiveFormat.footerMagic else { throw BackupArchiveError.notABackup }
                guard Int(count) == entries.count else { throw BackupArchiveError.truncated }
                offset += 8
                sawFooter = true
                break
            }
            guard marker[marker.startIndex] == BackupArchiveFormat.entryMarker else { throw BackupArchiveError.notABackup }
            guard let lengthData = try handle.read(upToCount: 2), lengthData.count == 2 else { throw BackupArchiveError.truncated }
            let nameLength = Int(lengthData.readBigEndian(UInt16.self, at: 0))
            guard nameLength > 0, nameLength <= BackupArchiveFormat.maxNameLength else { throw BackupArchiveError.invalidEntryName }
            guard let nameData = try handle.read(upToCount: nameLength), nameData.count == nameLength else {
                throw BackupArchiveError.truncated
            }
            guard let name = String(data: nameData, encoding: .utf8), !name.contains("..") else {
                throw BackupArchiveError.invalidEntryName
            }
            guard let meta = try handle.read(upToCount: 12), meta.count == 12 else { throw BackupArchiveError.truncated }
            let length = meta.readBigEndian(UInt64.self, at: 0)
            let crc = meta.readBigEndian(UInt32.self, at: 8)
            offset += 2 + UInt64(nameLength) + 12
            guard length <= fileSize, offset + length <= fileSize else { throw BackupArchiveError.truncated }
            guard entries[name] == nil else { throw BackupArchiveError.duplicateEntry(name) }
            entries[name] = Entry(name: name, offset: offset, length: length, crc: crc)
            orderedNames.append(name)
            offset += length
            try handle.seek(toOffset: offset)
        }
        guard sawFooter else { throw BackupArchiveError.truncated }
    }

    deinit {
        try? handle.close()
    }

    public func contains(_ name: String) -> Bool { entries[name] != nil }

    /// Reads and verifies an entry.
    public func data(for name: String) throws -> Data {
        guard let entry = entries[name] else { throw BackupArchiveError.missingEntry(name) }
        guard entry.length <= BackupArchiveFormat.maxEntrySize else { throw BackupArchiveError.entryTooLarge(name) }
        try handle.seek(toOffset: entry.offset)
        let data = try handle.read(upToCount: Int(entry.length)) ?? Data()
        guard data.count == Int(entry.length) else { throw BackupArchiveError.truncated }
        guard CRC32.checksum(data) == entry.crc else { throw BackupArchiveError.checksumMismatch(entry: name) }
        return data
    }

    /// Verifies every entry's checksum without retaining the data.
    public func verifyAll(progress: ((Double) -> Void)? = nil) throws {
        let total = Double(max(orderedNames.count, 1))
        for (index, name) in orderedNames.enumerated() {
            _ = try autoreleasepoolIfAvailable { try data(for: name) }
            progress?(Double(index + 1) / total)
        }
    }
}

@inline(__always)
func autoreleasepoolIfAvailable<T>(_ body: () throws -> T) rethrows -> T {
    #if canImport(ObjectiveC)
    return try autoreleasepool { try body() }
    #else
    return try body()
    #endif
}

// MARK: - Big-endian helpers

extension Data {
    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        var big = value.bigEndian
        Swift.withUnsafeBytes(of: &big) { append(contentsOf: $0) }
    }

    func readBigEndian<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T {
        var value: T = 0
        let size = MemoryLayout<T>.size
        for i in 0..<size {
            value = (value << 8) | T(self[self.startIndex + offset + i])
        }
        return value
    }
}
