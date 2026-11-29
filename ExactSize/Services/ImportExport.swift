import CoreTransferable
import ImageIO
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A photo delivered by the system Photos picker as a file. The picker runs
/// out of process, so no photo-library permission is needed to import, and
/// the file is copied into ExactSize's working folder straight away.
struct PickedPhoto: Transferable {
    let image: ImportedImage

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            // The received file is deleted when this closure returns, so copy it now.
            PickedPhoto(image: try WorkingFiles.importCopy(of: received.file, originalName: received.file.lastPathComponent))
        }
    }
}

/// Saves finished files to the photo library, byte for byte (the encoded file
/// is added as the asset's resource, not re-encoded). Uses add-only access,
/// requested the first time the user taps Save to Photos.
enum PhotoLibrarySaver {
    enum SaveError: LocalizedError {
        case denied
        var errorDescription: String? {
            "ExactSize doesn't have permission to add photos. Allow it in Settings › Privacy & Security › Photos, or use Save to Files."
        }
    }

    static func save(_ urls: [URL]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = url.lastPathComponent
                PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: options)
            }
        }
    }
}

/// "Save to Files": the system document picker in export mode, which copies
/// the files to a folder the user chooses.
struct DocumentExporter: UIViewControllerRepresentable {
    let urls: [URL]
    var onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onFinish(true) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onFinish(false) }
    }
}

/// Decodes small previews with ImageIO (never the full image) and caches them.
final class ThumbnailLoader: @unchecked Sendable {
    static let shared = ThumbnailLoader()
    private let cache = NSCache<NSString, UIImage>()

    init() {
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    func load(_ url: URL, maxPixel: Int) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }.value
        if let image {
            cache.setObject(image, forKey: key(url, maxPixel), cost: Int(image.size.width * image.size.height * 4))
        }
        return image
    }

    func removeAll() { cache.removeAllObjects() }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString { "\(url.path)#\(maxPixel)" as NSString }
}
