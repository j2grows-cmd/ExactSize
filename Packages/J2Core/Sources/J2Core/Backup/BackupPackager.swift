import Foundation

/// Describes a backup without loading its data. Written as `manifest.json`.
public struct BackupManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    /// The app's own snapshot schema version.
    public var schemaVersion: Int
    public var createdAt: Date
    public var appVersion: String
    public var recordCount: Int
    public var blobCount: Int
    /// Short human-readable lines shown before restoring (e.g. project names).
    public var summary: [String]

    public init(formatVersion: Int = Int(BackupArchiveFormat.currentVersion), schemaVersion: Int, createdAt: Date, appVersion: String, recordCount: Int, blobCount: Int, summary: [String]) {
        self.formatVersion = formatVersion
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.recordCount = recordCount
        self.blobCount = blobCount
        self.summary = summary
    }

    public static let entryName = "manifest.json"
}

/// A backup that has been opened with every checksum verified.
public struct LoadedBackup<Snapshot: Decodable> {
    public var manifest: BackupManifest
    public var snapshot: Snapshot
    public let reader: BackupArchiveReader

    /// Bytes of a binary entry (photo, attachment), or `nil` if absent.
    public func blob(named name: String) throws -> Data? {
        guard reader.contains(name) else { return nil }
        return try reader.data(for: name)
    }
}

/// Writes and reads app backups: a JSON snapshot of records, a manifest and
/// any number of binary blobs (photos, attachments) in one streaming archive.
///
/// Writing goes to a temporary `.partial` file that replaces the destination
/// only after the footer is written, so a failed or interrupted backup never
/// replaces a good one. Loading verifies every checksum before returning, so
/// nothing reaches the app's store from a damaged file.
public enum BackupPackager {
    public static let snapshotEntryName = "data.json"

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        // Reference-date doubles round-trip exactly, unlike ISO 8601 strings.
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }

    /// - Parameters:
    ///   - blobNames: archive entry names for binary data (e.g. "photos/<id>.jpg").
    ///   - blobData: returns the bytes for a name, or `nil` to skip it.
    /// - Returns: the names of blobs actually written.
    @discardableResult
    public static func write<Snapshot: Encodable>(snapshot: Snapshot, manifest: BackupManifest, blobNames: [String], to destination: URL,
                                                  blobData: (String) throws -> Data?, progress: ((Double) -> Void)? = nil) throws -> [String] {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).partial")
        defer { try? FileManager.default.removeItem(at: temporary) }

        let writer = try BackupArchiveWriter(url: temporary)
        var written: [String] = []
        let total = Double(max(blobNames.count, 1))
        for (index, name) in blobNames.enumerated() {
            try autoreleasepoolIfAvailable {
                if let data = try blobData(name) {
                    try writer.add(name: name, data: data)
                    written.append(name)
                }
            }
            progress?(Double(index + 1) / total * 0.9)
        }
        var manifest = manifest
        manifest.blobCount = written.count
        let encoder = makeEncoder()
        try writer.add(name: snapshotEntryName, data: encoder.encode(snapshot))
        try writer.add(name: BackupManifest.entryName, data: encoder.encode(manifest))
        try writer.finish()

        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: destination.path) {
                _ = try fm.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try fm.moveItem(at: temporary, to: destination)
            }
        } catch {
            throw BackupArchiveError.writeFailed(error.localizedDescription)
        }
        progress?(1)
        return written
    }

    public static func load<Snapshot: Decodable>(_ type: Snapshot.Type, from url: URL, progress: ((Double) -> Void)? = nil) throws -> LoadedBackup<Snapshot> {
        let reader = try BackupArchiveReader(url: url)
        try reader.verifyAll(progress: progress)
        let decoder = makeDecoder()
        let manifest = try decoder.decode(BackupManifest.self, from: reader.data(for: BackupManifest.entryName))
        let snapshot: Snapshot
        do {
            snapshot = try decoder.decode(Snapshot.self, from: reader.data(for: snapshotEntryName))
        } catch let error as BackupArchiveError {
            throw error
        } catch {
            throw BackupArchiveError.missingEntry(snapshotEntryName)
        }
        return LoadedBackup(manifest: manifest, snapshot: snapshot, reader: reader)
    }
}
