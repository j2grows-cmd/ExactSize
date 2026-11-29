import XCTest
@testable import J2Core

final class BackupTests: XCTestCase {
    struct Note: Codable, Equatable {
        var id: UUID
        var title: String
        var created: Date
    }

    struct Snapshot: Codable, Equatable {
        var notes: [Note]
    }

    var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("J2BackupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeSnapshot(_ count: Int = 3) -> Snapshot {
        Snapshot(notes: (0..<count).map { Note(id: UUID(), title: "Note \($0)", created: Date(timeIntervalSince1970: 1_700_000_000.123456 + Double($0))) })
    }

    func manifest(_ snapshot: Snapshot) -> BackupManifest {
        BackupManifest(schemaVersion: 1, createdAt: Date(), appVersion: "1.0 (1)", recordCount: snapshot.notes.count, blobCount: 0, summary: ["Test"])
    }

    func blob(_ name: String) -> Data { Data(name.utf8) + Data(repeating: 0xAB, count: 4096) }

    func write(_ snapshot: Snapshot, blobs: [String] = ["blobs/a.jpg", "blobs/b.jpg"], to name: String = "test.backup") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try BackupPackager.write(snapshot: snapshot, manifest: manifest(snapshot), blobNames: blobs, to: url) { self.blob($0) }
        return url
    }

    func testRoundTripPreservesRecordsAndBlobsExactly() throws {
        let snapshot = makeSnapshot()
        let url = try write(snapshot)
        let loaded = try BackupPackager.load(Snapshot.self, from: url)
        XCTAssertEqual(loaded.snapshot, snapshot, "dates keep sub-millisecond precision")
        XCTAssertEqual(loaded.manifest.blobCount, 2)
        XCTAssertEqual(try loaded.blob(named: "blobs/a.jpg"), blob("blobs/a.jpg"))
        XCTAssertNil(try loaded.blob(named: "blobs/missing.jpg"))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".partial") }
        XCTAssertEqual(leftovers, [])
    }

    func testSkippedBlobsAreNotCounted() throws {
        let url = directory.appendingPathComponent("skip.backup")
        let written = try BackupPackager.write(snapshot: makeSnapshot(), manifest: manifest(makeSnapshot()), blobNames: ["x", "y", "z"], to: url) { $0 == "y" ? nil : self.blob($0) }
        XCTAssertEqual(written, ["x", "z"])
        XCTAssertEqual(try BackupPackager.load(Snapshot.self, from: url).manifest.blobCount, 2)
    }

    func testTruncatedArchiveIsDetected() throws {
        let data = try Data(contentsOf: write(makeSnapshot()))
        for cut in [data.count - 1, data.count - 9, data.count / 2, 12] {
            let truncated = directory.appendingPathComponent("cut-\(cut).backup")
            try data.prefix(cut).write(to: truncated)
            XCTAssertThrowsError(try BackupPackager.load(Snapshot.self, from: truncated), "cut at \(cut)") {
                XCTAssertEqual($0 as? BackupArchiveError, .truncated, "cut at \(cut)")
            }
        }
    }

    func testCorruptionIsDetected() throws {
        let url = try write(makeSnapshot())
        var data = try Data(contentsOf: url)
        // Header (8) + marker (1) + name length (2) + "blobs/a.jpg" (11) + meta (12) + 10 bytes into the payload.
        data[8 + 1 + 2 + 11 + 12 + 10] ^= 0xFF
        try data.write(to: url)
        XCTAssertThrowsError(try BackupPackager.load(Snapshot.self, from: url)) {
            guard case .checksumMismatch = $0 as? BackupArchiveError else { return XCTFail("\($0)") }
        }
    }

    func testForeignAndEmptyFilesAreRejected() throws {
        let url = directory.appendingPathComponent("not.backup")
        try Data("definitely not a backup file".utf8).write(to: url)
        XCTAssertThrowsError(try BackupArchiveReader(url: url)) { XCTAssertEqual($0 as? BackupArchiveError, .notABackup) }
        let empty = directory.appendingPathComponent("empty.backup")
        try Data().write(to: empty)
        XCTAssertThrowsError(try BackupArchiveReader(url: empty)) { XCTAssertEqual($0 as? BackupArchiveError, .notABackup) }
    }

    func testFutureFormatVersionIsRejected() throws {
        var data = BackupArchiveFormat.magic
        data.appendBigEndian(UInt16(99))
        data.appendBigEndian(UInt16(0))
        let url = directory.appendingPathComponent("future.backup")
        try data.write(to: url)
        XCTAssertThrowsError(try BackupArchiveReader(url: url)) { XCTAssertEqual($0 as? BackupArchiveError, .unsupportedFormatVersion(99)) }
    }

    func testFailedWriteDoesNotReplaceExistingBackup() throws {
        let url = try write(makeSnapshot(), to: "existing.backup")
        let original = try Data(contentsOf: url)
        struct Boom: Error {}
        XCTAssertThrowsError(try BackupPackager.write(snapshot: makeSnapshot(), manifest: manifest(makeSnapshot()), blobNames: ["x"], to: url) { _ in throw Boom() })
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testWriterRejectsDuplicateUnsafeAndLateEntries() throws {
        let writer = try BackupArchiveWriter(url: directory.appendingPathComponent("names"))
        try writer.add(name: "a", data: Data())
        XCTAssertThrowsError(try writer.add(name: "a", data: Data())) { XCTAssertEqual($0 as? BackupArchiveError, .duplicateEntry("a")) }
        XCTAssertThrowsError(try writer.add(name: "../escape", data: Data())) { XCTAssertEqual($0 as? BackupArchiveError, .invalidEntryName) }
        try writer.finish()
        XCTAssertThrowsError(try writer.add(name: "late", data: Data())) { XCTAssertEqual($0 as? BackupArchiveError, .archiveFinished) }
    }

    func testOversizedEntryIsRejectedWithoutLoadingIt() throws {
        // A structurally valid archive whose entry claims to exceed the limit.
        // The payload is sparse, so no real disk space is used.
        let url = directory.appendingPathComponent("huge.backup")
        let name = Data("data.json".utf8)
        let length = BackupArchiveFormat.maxEntrySize + 1
        var header = BackupArchiveFormat.magic
        header.appendBigEndian(BackupArchiveFormat.currentVersion)
        header.appendBigEndian(UInt16(0))
        header.append(0x45)
        header.appendBigEndian(UInt16(name.count))
        header.append(name)
        header.appendBigEndian(length)
        header.appendBigEndian(UInt32(0))
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: header))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(header.count) + length)
        try handle.seekToEnd()
        var footer = Data([0x5A])
        footer.appendBigEndian(UInt32(1))
        footer.append(BackupArchiveFormat.footerMagic)
        try handle.write(contentsOf: footer)
        try handle.close()

        let reader = try BackupArchiveReader(url: url)
        XCTAssertThrowsError(try reader.data(for: "data.json")) { XCTAssertEqual($0 as? BackupArchiveError, .entryTooLarge("data.json")) }
    }

    func testCRC32KnownValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        var incremental = CRC32()
        incremental.update(Data("1234".utf8))
        incremental.update(Data("56789".utf8))
        XCTAssertEqual(incremental.checksum, 0xCBF4_3926)
    }

    func testLargeBlobCollectionStreams() throws {
        let names = (0..<1500).map { "blobs/\($0).jpg" }
        let payload = Data(repeating: 0x5A, count: 64 * 1024)
        let url = directory.appendingPathComponent("large.backup")
        assertCompletes(within: 60) {
            _ = try? BackupPackager.write(snapshot: makeSnapshot(1), manifest: manifest(makeSnapshot(1)), blobNames: names, to: url) { _ in payload }
        }
        let loaded = try BackupPackager.load(Snapshot.self, from: url)
        XCTAssertEqual(loaded.manifest.blobCount, 1500)
    }
}
