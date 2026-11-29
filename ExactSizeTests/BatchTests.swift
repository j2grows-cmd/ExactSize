import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ExactSize

final class BatchProcessorTests: XCTestCase {
    private var directory: URL!
    private var outputs: URL!

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
        outputs = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outputs, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func images(_ count: Int, size: Int = 1200) throws -> [ImportedImage] {
        try (0..<count).map { index in
            try TestImages.importImage(TestImages.noisy(width: size, height: size * 3 / 4, seed: UInt64(index + 1)), type: .png,
                                       name: "photo-\(index).png", in: directory)
        }
    }

    private var settings: ProcessingSettings {
        var settings = ProcessingSettings()
        settings.target = SizeTarget(bytes: 100_000)
        return settings
    }

    func testSharedSettingsApplyToEveryImage() async throws {
        let batch = try images(3)
        let results = await BatchProcessor.run(batch, settings: settings, outputDirectory: outputs) { _, _ in }
        XCTAssertEqual(results.count, 3)
        for result in results {
            let output = try XCTUnwrap(result.processed)
            XCTAssertLessThanOrEqual(try TestImages.fileSize(output.outputURL), 100_000)
            XCTAssertEqual(output.format, .jpeg)
        }
        XCTAssertEqual(Set(results.compactMap { $0.processed?.outputURL.lastPathComponent }).count, 3, "distinct output files")
    }

    func testOneFailureDoesNotAffectOthers() async throws {
        var batch = try images(4)
        // Corrupt the third file after import, as if it were damaged.
        try Data("garbage".utf8).write(to: batch[2].url)
        batch[2] = ImportedImage(id: batch[2].id, url: batch[2].url, originalName: "broken.jpg", info: batch[2].info)
        let recorder = ResultRecorder()
        let results = await BatchProcessor.run(batch, settings: settings, outputDirectory: outputs) { index, result in
            await recorder.record(index, result)
        }
        XCTAssertNotNil(results[0].processed)
        XCTAssertNotNil(results[1].processed)
        guard case .failure(let message) = results[2] else { return XCTFail("expected failure, got \(results[2])") }
        XCTAssertFalse(message.isEmpty)
        XCTAssertNotNil(results[3].processed)
        let progress = await recorder.indices
        XCTAssertEqual(progress, [0, 1, 2, 3], "progress is reported for every image in order")
        for output in results.compactMap(\.processed) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: output.outputURL.path))
        }
    }

    func testCancellationKeepsFinishedOutputs() async throws {
        let batch = try images(6)
        let settings = self.settings, outputs: URL = self.outputs
        let task = Task {
            await BatchProcessor.run(batch, settings: settings, outputDirectory: outputs) { index, _ in
                // Cancel the run itself once two images are done.
                if index == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        let results = await task.value
        XCTAssertEqual(results.count, 6)
        XCTAssertNotNil(results[0].processed)
        XCTAssertNotNil(results[1].processed)
        XCTAssertEqual(Array(results[2...]), Array(repeating: .cancelled, count: 4))
        let files = try FileManager.default.contentsOfDirectory(atPath: outputs.path)
        XCTAssertEqual(files.count, 2, "only finished outputs exist, no partial files")
    }

    func testCancellingMidImageStopsPromptly() async throws {
        let batch = try images(3, size: 3000)
        var tight = settings
        tight.target = SizeTarget(bytes: 20_000)
        let outputs: URL = self.outputs
        let task = Task { await BatchProcessor.run(batch, settings: tight, outputDirectory: outputs) { _, _ in } }
        try await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        let results = await task.value
        XCTAssertEqual(results.count, 3)
        for result in results {
            if case .failure(let message) = result { XCTFail("cancellation must not look like a failure: \(message)") }
        }
        XCTAssertTrue(results.contains(.cancelled))
        let written = try FileManager.default.contentsOfDirectory(atPath: outputs.path).count
        XCTAssertEqual(written, results.compactMap(\.processed).count, "no partial output for a cancelled image")
    }
}

private actor ResultRecorder {
    private(set) var indices: [Int] = []
    func record(_ index: Int, _ result: BatchItemResult) { indices.append(index) }
}

@MainActor
final class WorkspaceTests: XCTestCase {
    override func setUp() {
        WorkingFiles.purgeAll()
    }

    override func tearDown() {
        WorkingFiles.purgeAll()
    }

    private func importSamples(_ count: Int, into workspace: Workspace) throws -> URL {
        let directory = try temporaryDirectory()
        var imported: [ImportedImage] = []
        for index in 0..<count {
            let url = directory.appendingPathComponent("source-\(index).jpg")
            try TestImages.write(TestImages.noisy(width: 1600, height: 1200, seed: UInt64(index + 10)), type: .jpeg, to: url)
            imported.append(try WorkingFiles.importCopy(of: url))
        }
        workspace.add(imported)
        return directory
    }

    private func waitUntilFinished(_ workspace: Workspace, timeout: TimeInterval = 60) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while workspace.isProcessing {
            if Date() > deadline { return XCTFail("processing did not finish") }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testImportCopiesAndNeverTouchesTheSource() throws {
        let workspace = Workspace(settings: ProcessingSettings())
        let directory = try importSamples(2, into: workspace)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertEqual(workspace.images.count, 2)
        for image in workspace.images {
            XCTAssertTrue(image.url.path.hasPrefix(WorkingFiles.importsDirectory.path), "works on a private copy")
            XCTAssertEqual(image.info.pixelSize, PixelSize(width: 1600, height: 1200))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2, "sources still there")
    }

    func testProcessRecordsResultsAndCleansUpOnStartOver() async throws {
        let workspace = Workspace(settings: ProcessingSettings(target: SizeTarget(bytes: 200_000)))
        let directory = try importSamples(2, into: workspace)
        defer { try? FileManager.default.removeItem(at: directory) }
        workspace.process()
        XCTAssertTrue(workspace.isProcessing)
        try await waitUntilFinished(workspace)
        XCTAssertEqual(workspace.successfulOutputs.count, 2)
        XCTAssertEqual(workspace.completedRuns, 1)
        XCTAssertFalse(workspace.wasCancelled)
        let firstRun = workspace.successfulOutputs.map(\.outputURL)

        // A new run replaces the previous results and deletes their files.
        workspace.process()
        try await waitUntilFinished(workspace)
        for url in firstRun { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "old outputs removed") }
        XCTAssertEqual(workspace.successfulOutputs.count, 2)

        workspace.startOver()
        XCTAssertTrue(workspace.images.isEmpty)
        XCTAssertTrue(workspace.results.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: WorkingFiles.root.path), "working files deleted")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2, "sources untouched")
    }

    func testCancelFromWorkspace() async throws {
        let workspace = Workspace(settings: ProcessingSettings(target: SizeTarget(bytes: 50_000)))
        let directory = try importSamples(5, into: workspace)
        defer { try? FileManager.default.removeItem(at: directory) }
        workspace.process()
        workspace.cancel()
        try await waitUntilFinished(workspace)
        XCTAssertTrue(workspace.wasCancelled)
        XCTAssertNil(workspace.progress)
        XCTAssertEqual(workspace.results.count, 5, "every image has an outcome")
        XCTAssertFalse(workspace.results.values.contains { if case .failure = $0 { return true } else { return false } })
    }

    func testRemovingAnImageDeletesItsCopy() throws {
        let workspace = Workspace(settings: ProcessingSettings())
        let directory = try importSamples(2, into: workspace)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try XCTUnwrap(workspace.images.first)
        workspace.remove(first)
        XCTAssertEqual(workspace.images.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertEqual(workspace.selected?.id, workspace.images.first?.id)
    }

    func testZipOfResults() async throws {
        let workspace = Workspace(settings: ProcessingSettings(target: SizeTarget(bytes: 100_000)))
        let directory = try importSamples(3, into: workspace)
        defer { try? FileManager.default.removeItem(at: directory) }
        workspace.process()
        try await waitUntilFinished(workspace)
        let zip = try TemporaryFiles.makeExportsDirectory().appendingPathComponent("test.zip")
        try ZipArchive.create(at: zip, files: workspace.successfulOutputs.map(\.outputURL))
        let total = workspace.successfulOutputs.map(\.byteCount).reduce(0, +)
        let zipSize = try TestImages.fileSize(zip)
        XCTAssertGreaterThan(zipSize, total)
        XCTAssertLessThan(zipSize, total + 3 * 200, "stored entries add only headers")
        WorkingFiles.purgeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: zip.path), "ZIP exports are temporary too")
    }
}

final class ConfigurationTests: XCTestCase {
    func testIdentifiersAreConsistent() {
        XCTAssertEqual(AppConfiguration.bundleIdentifier, "uk.co.j2grows.exactsize")
        XCTAssertEqual(Bundle.main.bundleIdentifier, AppConfiguration.bundleIdentifier, "AppConfiguration must match PRODUCT_BUNDLE_IDENTIFIER")
    }

    func testPhotoLibraryAddUsageIsDeclared() {
        let usage = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") as? String
        XCTAssertFalse(usage?.isEmpty ?? true, "Save to Photos needs an add-only usage description")
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription"), "full library read access is never requested")
    }
}

final class StorageTests: XCTestCase {
    func testOutOfSpaceDetection() {
        XCTAssertTrue(StorageCheck.isOutOfSpace(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)))
        XCTAssertTrue(StorageCheck.isOutOfSpace(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))))
        let wrapped = NSError(domain: "Wrapper", code: 1, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        XCTAssertTrue(StorageCheck.isOutOfSpace(wrapped))
        XCTAssertFalse(StorageCheck.isOutOfSpace(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)))
    }

    func testFileNamesAreSanitised() {
        XCTAssertEqual(TemporaryFiles.safeFileName("../../etc/passwd"), "etcpasswd")
        XCTAssertEqual(TemporaryFiles.safeFileName("My Photo.jpg"), "My-Photo.jpg")
        XCTAssertEqual(TemporaryFiles.safeFileName("///"), "Export")
        let image = ImportedImage(id: UUID(), url: URL(fileURLWithPath: "/tmp/x.heic"), originalName: "IMG_0001.HEIC",
                                  info: ImageInfo(pixelSize: PixelSize(width: 1, height: 1), typeIdentifier: nil, fileSize: 1, hasAlpha: false, orientation: 1))
        XCTAssertEqual(image.outputName, "IMG_0001-exactsize")
    }
}
