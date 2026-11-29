import Foundation

/// An image the user imported. `url` is ExactSize's own private copy in the
/// temporary folder: the original in Photos or Files is only ever read once
/// to make this copy, and is never modified.
struct ImportedImage: Identifiable, Hashable, Sendable {
    let id: UUID
    let url: URL
    let originalName: String
    let info: ImageInfo

    /// The file name as words, for VoiceOver ("Mountain-Lake.jpg" → "Mountain Lake").
    var readableName: String {
        let stem = (originalName as NSString).deletingPathExtension
        let words = stem.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? "Photo" : words
    }

    /// File name for outputs, e.g. "IMG_1234" becomes "IMG_1234-exactsize".
    var outputName: String {
        let stem = (originalName as NSString).deletingPathExtension
        return (stem.isEmpty ? "Photo" : stem) + "-exactsize"
    }
}

/// The outcome of one image in a batch.
enum BatchItemResult: Hashable, Sendable {
    case success(ProcessedImage)
    case failure(String)
    case cancelled

    var processed: ProcessedImage? {
        if case .success(let image) = self { return image }
        return nil
    }
}

struct BatchProgress: Sendable, Equatable {
    var completed: Int
    var total: Int
    var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }
}

/// Processes images one at a time, so memory use is that of a single image
/// regardless of batch size. A failure affects only its own image, and
/// cancelling keeps every output finished so far.
enum BatchProcessor {
    static func run(
        _ images: [ImportedImage],
        settings: ProcessingSettings,
        outputDirectory: URL,
        onResult: @Sendable (Int, BatchItemResult) async -> Void
    ) async -> [BatchItemResult] {
        var results: [BatchItemResult] = []
        results.reserveCapacity(images.count)
        for (index, image) in images.enumerated() {
            let result: BatchItemResult
            if Task.isCancelled {
                result = .cancelled
            } else {
                result = autoreleasepool { processOne(image, settings: settings, outputDirectory: outputDirectory) }
            }
            results.append(result)
            await onResult(index, result)
        }
        return results
    }

    private static func processOne(_ image: ImportedImage, settings: ProcessingSettings, outputDirectory: URL) -> BatchItemResult {
        do {
            return .success(try ImageProcessor.process(image.url, settings: settings, outputDirectory: outputDirectory, outputName: image.outputName))
        } catch ImageProcessingError.cancelled {
            return .cancelled
        } catch {
            return .failure(StorageCheck.message(for: error))
        }
    }
}

// MARK: - Working files

/// ExactSize's temporary working area:
///
///     tmp/ExactSize/Imports/   private copies of imported images
///     tmp/ExactSize/Outputs/   processed results (one folder per run)
///     tmp/Exports/             ZIP archives for sharing (template convention)
///
/// Everything is removed at launch, on "Start over" and when a new run
/// replaces the previous results. Nothing here is ever the user's original.
enum WorkingFiles {
    static var root: URL { FileManager.default.temporaryDirectory.appendingPathComponent("ExactSize", isDirectory: true) }
    static var importsDirectory: URL { root.appendingPathComponent("Imports", isDirectory: true) }
    static var outputsDirectory: URL { root.appendingPathComponent("Outputs", isDirectory: true) }

    static func purgeAll() {
        try? FileManager.default.removeItem(at: root)
        TemporaryFiles.purgeExports()
    }

    static func purgeOutputs() {
        try? FileManager.default.removeItem(at: outputsDirectory)
        TemporaryFiles.purgeExports()
    }

    static func newOutputDirectory() throws -> URL {
        let url = outputsDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Copies a file into the imports folder and inspects it. The source is
    /// only read.
    static func importCopy(of source: URL, originalName: String? = nil) throws -> ImportedImage {
        try FileManager.default.createDirectory(at: importsDirectory, withIntermediateDirectories: true)
        let id = UUID()
        let ext = source.pathExtension.isEmpty ? "img" : source.pathExtension
        let destination = importsDirectory.appendingPathComponent(id.uuidString).appendingPathExtension(ext)
        try FileManager.default.copyItem(at: source, to: destination)
        do {
            let info = try ImageInspector.inspect(destination)
            return ImportedImage(id: id, url: destination, originalName: originalName ?? source.lastPathComponent, info: info)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static func remove(_ image: ImportedImage) {
        try? FileManager.default.removeItem(at: image.url)
    }
}
