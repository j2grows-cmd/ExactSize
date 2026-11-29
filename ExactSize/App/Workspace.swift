import Foundation
import Observation
import os

/// The state of one Import → Configure → Export session.
@MainActor
@Observable
final class Workspace {
    private(set) var images: [ImportedImage] = []
    var selectedID: UUID?
    var settings: ProcessingSettings {
        didSet { SettingsStore.save(settings) }
    }

    private(set) var isImporting = false
    private(set) var results: [UUID: BatchItemResult] = [:]
    private(set) var progress: BatchProgress?
    private(set) var wasCancelled = false
    /// Increments when a run finishes; drives haptics and navigation.
    private(set) var completedRuns = 0

    private var runTask: Task<Void, Never>?
    private static let logger = Logger(subsystem: AppConfiguration.bundleIdentifier, category: "Workspace")

    init(settings: ProcessingSettings = SettingsStore.load()) {
        var settings = settings
        if !settings.format.isSupportedForEncoding { settings.format = .jpeg }
        self.settings = settings
    }

    var selected: ImportedImage? {
        images.first { $0.id == selectedID } ?? images.first
    }

    var isProcessing: Bool { runTask != nil }

    var successfulOutputs: [ProcessedImage] {
        images.compactMap { results[$0.id]?.processed }
    }

    var hasTransparentImages: Bool { images.contains { $0.info.hasAlpha } }

    // MARK: Importing

    /// Adds already-copied images (from the Photos picker or Files).
    func add(_ newImages: [ImportedImage]) {
        images.append(contentsOf: newImages)
        if selectedID == nil { selectedID = newImages.first?.id }
        clearResults()
    }

    /// Copies files chosen in the Files app. Security-scoped access is held only
    /// while reading; originals are never written to.
    func importFiles(_ urls: [URL]) async -> [String] {
        isImporting = true
        defer { isImporting = false }
        var imported: [ImportedImage] = []
        var failures: [String] = []
        for url in urls {
            let result: Result<ImportedImage, Error> = await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var coordinatorError: NSError?
                var outcome: Result<ImportedImage, Error> = .failure(ImageProcessingError.unreadable)
                NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordinatorError) { readURL in
                    outcome = Result { try WorkingFiles.importCopy(of: readURL, originalName: url.lastPathComponent) }
                }
                if let coordinatorError { return .failure(coordinatorError) }
                return outcome
            }.value
            switch result {
            case .success(let image): imported.append(image)
            case .failure(let error):
                Self.logger.error("Import failed: \(error.localizedDescription, privacy: .private)")
                failures.append("\(url.lastPathComponent): \(StorageCheck.message(for: error))")
            }
        }
        add(imported)
        return failures
    }

    func beginImport() { isImporting = true }
    func endImport() { isImporting = false }

    func remove(_ image: ImportedImage) {
        guard !isProcessing else { return }
        images.removeAll { $0.id == image.id }
        WorkingFiles.remove(image)
        if selectedID == image.id { selectedID = images.first?.id }
        clearResults()
    }

    /// Clears everything and deletes ExactSize's working copies and outputs.
    func startOver() {
        cancel()
        images = []
        selectedID = nil
        results = [:]
        progress = nil
        WorkingFiles.purgeAll()
    }

    // MARK: Processing

    func process() {
        guard runTask == nil, !images.isEmpty else { return }
        clearResults()
        wasCancelled = false
        let batch = images
        let settings = settings
        progress = BatchProgress(completed: 0, total: batch.count)
        runTask = Task {
            var finished: [BatchItemResult] = []
            do {
                let directory = try WorkingFiles.newOutputDirectory()
                finished = await Self.runBatch(batch, settings: settings, directory: directory) { index, result in
                    await self.record(result, for: batch[index].id, completed: index + 1)
                }
            } catch {
                for image in batch { self.results[image.id] = .failure(StorageCheck.message(for: error)) }
            }
            self.finishRun(cancelled: finished.contains(.cancelled))
        }
    }

    private func record(_ result: BatchItemResult, for id: UUID, completed: Int) {
        results[id] = result
        progress?.completed = completed
    }

    /// Runs off the main actor so the UI stays responsive.
    nonisolated private static func runBatch(_ batch: [ImportedImage], settings: ProcessingSettings, directory: URL,
                                             onResult: @escaping @Sendable (Int, BatchItemResult) async -> Void) async -> [BatchItemResult] {
        await BatchProcessor.run(batch, settings: settings, outputDirectory: directory, onResult: onResult)
    }

    func cancel() {
        runTask?.cancel()
    }

    private func finishRun(cancelled: Bool) {
        runTask = nil
        wasCancelled = cancelled
        progress = nil
        completedRuns += 1
    }

    private func clearResults() {
        guard runTask == nil else { return }
        if !results.isEmpty { WorkingFiles.purgeOutputs() }
        results = [:]
    }
}

/// Remembers the last-used settings between launches (UserDefaults, CA92.1).
enum SettingsStore {
    static let key = "settings.processing.v1"

    static func load(defaults: UserDefaults = .standard) -> ProcessingSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(ProcessingSettings.self, from: data) else { return ProcessingSettings() }
        return settings
    }

    static func save(_ settings: ProcessingSettings, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: key) }
    }
}
