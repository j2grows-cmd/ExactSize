import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Inspecting sources

/// What ExactSize knows about an image file without decoding its pixels.
struct ImageInfo: Hashable, Sendable {
    /// Display dimensions, with the EXIF orientation applied (a portrait photo
    /// stored sideways reports its portrait size).
    var pixelSize: PixelSize
    var typeIdentifier: String?
    var fileSize: Int
    var hasAlpha: Bool
    /// EXIF/TIFF orientation, 1–8.
    var orientation: UInt32

    var formatName: String { FormatNames.shortName(for: typeIdentifier) }
}

enum ImageProcessingError: LocalizedError, Equatable {
    case unreadable
    case encodingFailed(OutputFormat)
    case formatUnsupported(OutputFormat)
    case targetUnreachable(target: Int, smallest: Int?)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "This file isn't an image ExactSize can read."
        case .encodingFailed(let format):
            return "The image couldn't be saved as \(format.displayName)."
        case .formatUnsupported(let format):
            return "This device can't create \(format.displayName) files. Choose JPEG or PNG."
        case let .targetUnreachable(target, smallest):
            var message = "This photo can't be made smaller than \(ByteCountText.string(target))"
            if let smallest {
                message += " without becoming unusable: the smallest acceptable version is \(ByteCountText.string(smallest))."
            } else {
                message += "."
            }
            return message + " Try a larger size limit or JPEG format."
        case .cancelled:
            return "Cancelled."
        }
    }
}

enum ImageInspector {
    static func inspect(_ url: URL) throws -> ImageInfo {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ImageProcessingError.unreadable
        }
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return try inspect(source, fileSize: fileSize)
    }

    static func inspect(_ source: CGImageSource, fileSize: Int) throws -> ImageInfo {
        guard CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else {
            throw ImageProcessingError.unreadable
        }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let swapsSides = (5...8).contains(orientation)
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue ?? false
        return ImageInfo(
            pixelSize: swapsSides ? PixelSize(width: height, height: width) : PixelSize(width: width, height: height),
            typeIdentifier: CGImageSourceGetType(source) as String?,
            fileSize: fileSize,
            hasAlpha: hasAlpha,
            orientation: orientation
        )
    }
}

// MARK: - Result

/// One finished output file.
struct ProcessedImage: Hashable, Sendable {
    var outputURL: URL
    var byteCount: Int
    var pixelSize: PixelSize
    var format: OutputFormat
    /// The encoder quality used (0–1). `nil` for PNG or an untouched copy.
    var quality: Double?
    /// Plain-language compromises made to meet the settings, e.g. reduced
    /// dimensions. Empty when nothing had to give.
    var notes: [String]
    /// True when the original already met every setting and was copied byte for byte.
    var copiedOriginal: Bool
}

// MARK: - Processing

/// Resizes, converts and compresses one image file.
///
/// Memory: the source is decoded once with ImageIO at the size actually
/// needed (a 48 MP photo reduced to 1,600 px is never fully decoded), every
/// encode measures the real bytes produced, and only the best candidate so far
/// is kept.
enum ImageProcessor {
    /// Quality used when there's no size target.
    static let defaultQuality = 0.9
    /// Highest quality tried: above this, files grow fast with no visible gain.
    static let maximumQuality = 0.95
    /// Below this, JPEG artefacts become obvious, so ExactSize reduces the
    /// dimensions instead of lowering quality further.
    static let preferredMinimumQuality = 0.4
    /// Absolute last resort, only on an already tiny image.
    static let lastResortQuality = 0.1
    /// Outputs are never made smaller than this on their longest side.
    static let minimumLongestSide = 32
    static let searchSteps = 6

    static func process(
        _ inputURL: URL,
        settings: ProcessingSettings,
        outputDirectory: URL,
        outputName: String
    ) throws -> ProcessedImage {
        guard settings.format.isSupportedForEncoding else { throw ImageProcessingError.formatUnsupported(settings.format) }
        guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ImageProcessingError.unreadable
        }
        let fileSize = (try? inputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let info = try ImageInspector.inspect(source, fileSize: fileSize)
        let plan = ResizeGeometry.plan(source: info.pixelSize, mode: settings.resize, preventUpscaling: settings.preventUpscaling)
        let destination = uniqueURL(in: outputDirectory, name: outputName, fileExtension: settings.format.fileExtension)
        var notes: [String] = []
        if plan.upscalingPrevented {
            notes.append("Kept at \(plan.canvas) because enlarging is turned off.")
        }

        // An original that already meets every setting is copied untouched:
        // re-encoding it could only lose quality.
        if canCopyOriginal(info: info, plan: plan, settings: settings) {
            try FileManager.default.copyItem(at: inputURL, to: destination)
            return ProcessedImage(outputURL: destination, byteCount: info.fileSize, pixelSize: info.pixelSize,
                                  format: settings.format, quality: nil,
                                  notes: ["Already within the limit, so the original file was copied unchanged."],
                                  copiedOriginal: true)
        }

        try checkCancellation()
        let flatten = info.hasAlpha && !settings.format.keepsTransparency
        if flatten {
            notes.append("Transparent areas were filled with white because \(settings.format.displayName) doesn't keep transparency.")
        }
        guard let base = render(source, plan: plan, flatten: flatten) else { throw ImageProcessingError.unreadable }
        let metadata = settings.removeMetadata ? nil : preservedMetadata(source)
        let sameFormatAndSize = plan.canvas == info.pixelSize && info.typeIdentifier == settings.format.utType.identifier
        // Re-encoding a lossy original at the same size shouldn't make it bigger.
        let preferredCap = sameFormatAndSize && settings.format.isLossy ? info.fileSize : nil

        let outcome = try compress(base, format: settings.format, target: settings.target?.bytes,
                                   preferredCap: preferredCap, metadata: metadata)
        if outcome.pixelSize != plan.canvas {
            notes.append("Dimensions reduced from \(plan.canvas) to \(outcome.pixelSize) to fit \(ByteCountText.string(settings.target?.bytes ?? 0)).")
        }
        if let quality = outcome.quality, quality < preferredMinimumQuality {
            notes.append("Quality lowered to \(Int((quality * 100).rounded()))% to fit. Some blockiness may be visible.")
        }
        try outcome.data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return ProcessedImage(outputURL: destination, byteCount: outcome.data.count, pixelSize: outcome.pixelSize,
                              format: settings.format, quality: outcome.quality, notes: notes, copiedOriginal: false)
    }

    static func canCopyOriginal(info: ImageInfo, plan: ResizePlan, settings: ProcessingSettings) -> Bool {
        guard !settings.removeMetadata,
              plan.canvas == info.pixelSize, !plan.isCropping,
              info.typeIdentifier == settings.format.utType.identifier,
              info.fileSize > 0 else { return false }
        if let target = settings.target { return info.fileSize <= target.bytes }
        return true
    }

    // MARK: Compression

    struct Outcome {
        var data: Data
        var pixelSize: PixelSize
        var quality: Double?
    }

    /// Finds the best-looking encoding of `base` within `target` bytes,
    /// measuring every candidate. Lossy formats search quality first and only
    /// reduce dimensions when even `preferredMinimumQuality` is too large.
    static func compress(_ base: CGImage, format: OutputFormat, target: Int?,
                         preferredCap: Int? = nil, metadata: [CFString: Any]? = nil) throws -> Outcome {
        let baseSize = PixelSize(width: base.width, height: base.height)

        guard let target else {
            let data = try encode(base, format: format, quality: format.isLossy ? defaultQuality : nil, metadata: metadata)
            if let cap = preferredCap, data.count > cap,
               case let .found(capped, quality) = try searchQuality(base, format: format, target: cap, upper: defaultQuality, metadata: metadata) {
                return Outcome(data: capped, pixelSize: baseSize, quality: quality)
            }
            return Outcome(data: data, pixelSize: baseSize, quality: format.isLossy ? defaultQuality : nil)
        }

        if format.isLossy, let cap = preferredCap, cap < target,
           case let .found(capped, quality) = try searchQuality(base, format: format, target: cap, upper: maximumQuality, metadata: metadata) {
            return Outcome(data: capped, pixelSize: baseSize, quality: quality)
        }

        var image = base
        var size = baseSize
        var smallestSeen: Int?
        for _ in 0..<14 {
            try checkCancellation()
            if format.isLossy {
                let atFloor: Int
                switch try searchQuality(image, format: format, target: target, upper: maximumQuality, metadata: metadata) {
                case let .found(data, quality):
                    return Outcome(data: data, pixelSize: size, quality: quality)
                case let .tooLarge(floorBytes):
                    atFloor = floorBytes
                }
                smallestSeen = min(smallestSeen ?? atFloor, atFloor)
                if size.longestSide <= minimumLongestSide {
                    let last = try encode(image, format: format, quality: lastResortQuality, metadata: metadata)
                    if last.count <= target { return Outcome(data: last, pixelSize: size, quality: lastResortQuality) }
                    throw ImageProcessingError.targetUnreachable(target: target, smallest: last.count)
                }
                size = nextSize(size, measured: atFloor, target: target)
            } else {
                let data = try encode(image, format: format, quality: nil, metadata: metadata)
                if data.count <= target { return Outcome(data: data, pixelSize: size, quality: nil) }
                smallestSeen = min(smallestSeen ?? data.count, data.count)
                if size.longestSide <= minimumLongestSide {
                    throw ImageProcessingError.targetUnreachable(target: target, smallest: data.count)
                }
                size = nextSize(size, measured: data.count, target: target)
            }
            // Always scale from the full-quality base so softening doesn't accumulate.
            guard let scaled = scale(base, to: size) else { throw ImageProcessingError.encodingFailed(format) }
            image = scaled
        }
        throw ImageProcessingError.targetUnreachable(target: target, smallest: smallestSeen)
    }

    /// The next, smaller size to try. Encoded size scales roughly with pixel
    /// count, so the side scale is the square root of the byte ratio, with a
    /// margin, and each step is between 25% and 90% of the current size.
    static func nextSize(_ size: PixelSize, measured: Int, target: Int) -> PixelSize {
        let ratio = Double(target) / Double(max(measured, 1))
        let factor = min(0.9, max(0.25, ratio.squareRoot() * 0.92))
        var next = size.scaled(by: factor)
        if next.longestSide < minimumLongestSide {
            next = size.scaled(by: Double(minimumLongestSide) / Double(size.longestSide))
        }
        return next
    }

    enum QualitySearch {
        case found(Data, quality: Double)
        /// Even `preferredMinimumQuality` exceeds the target; carries its measured size.
        case tooLarge(floorBytes: Int)
    }

    /// Binary search for the highest quality within `target`, measuring
    /// every candidate (about eight encodes).
    private static func searchQuality(_ image: CGImage, format: OutputFormat, target: Int, upper: Double,
                                      metadata: [CFString: Any]?) throws -> QualitySearch {
        let top = try encode(image, format: format, quality: upper, metadata: metadata)
        if top.count <= target { return .found(top, quality: upper) }
        try checkCancellation()
        var low = preferredMinimumQuality
        var lowData = try encode(image, format: format, quality: low, metadata: metadata)
        guard lowData.count <= target else { return .tooLarge(floorBytes: lowData.count) }
        var high = upper
        for _ in 0..<searchSteps {
            try checkCancellation()
            let mid = (low + high) / 2
            let data = try encode(image, format: format, quality: mid, metadata: metadata)
            if data.count <= target {
                low = mid
                lowData = data
            } else {
                high = mid
            }
        }
        return .found(lowData, quality: low)
    }

    // MARK: Rendering

    /// Decodes `source` with its orientation applied, at no more than the
    /// pixels `plan` needs, and lays it out on the output canvas.
    static func render(_ source: CGImageSource, plan: ResizePlan, flatten: Bool) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: plan.scaledSource.longestSide
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if !flatten, !plan.isCropping, decoded.colorSpace?.model == .rgb,
           decoded.width == plan.canvas.width, decoded.height == plan.canvas.height {
            return decoded
        }
        return draw(decoded, canvas: plan.canvas, imageSize: plan.scaledSource, flatten: flatten, colorSpace: decoded.colorSpace)
    }

    static func scale(_ image: CGImage, to size: PixelSize) -> CGImage? {
        draw(image, canvas: size, imageSize: size, flatten: image.alphaInfo == .none || image.alphaInfo == .noneSkipLast || image.alphaInfo == .noneSkipFirst,
             colorSpace: image.colorSpace)
    }

    private static func draw(_ image: CGImage, canvas: PixelSize, imageSize: PixelSize, flatten: Bool, colorSpace: CGColorSpace?) -> CGImage? {
        let space = (colorSpace?.model == .rgb ? colorSpace : nil) ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let alphaInfo: CGImageAlphaInfo = flatten ? .noneSkipLast : .premultipliedLast
        guard let context = CGContext(data: nil, width: canvas.width, height: canvas.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: alphaInfo.rawValue) else { return nil }
        context.interpolationQuality = .high
        let canvasRect = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
        if flatten {
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(canvasRect)
        }
        // Centre the scaled image: cropping trims equally from both sides.
        let rect = CGRect(x: Double(canvas.width - imageSize.width) / 2, y: Double(canvas.height - imageSize.height) / 2,
                          width: Double(imageSize.width), height: Double(imageSize.height))
        context.draw(image, in: rect)
        return context.makeImage()
    }

    // MARK: Encoding

    static func encode(_ image: CGImage, format: OutputFormat, quality: Double?, metadata: [CFString: Any]?) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else {
            throw ImageProcessingError.formatUnsupported(format)
        }
        var properties = metadata ?? [:]
        if let quality, format.isLossy {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageProcessingError.encodingFailed(format) }
        return data as Data
    }

    /// The descriptive metadata kept when "Remove metadata" is off: EXIF, GPS,
    /// TIFF, IPTC and resolution. Orientation is reset to "up" because the
    /// rotation has already been applied to the pixels.
    static func preservedMetadata(_ source: CGImageSource) -> [CFString: Any]? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        var kept: [CFString: Any] = [:]
        for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary,
                    kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
            if let value = properties[key] { kept[key] = value }
        }
        if var exif = kept[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif.removeValue(forKey: kCGImagePropertyExifPixelXDimension)
            exif.removeValue(forKey: kCGImagePropertyExifPixelYDimension)
            kept[kCGImagePropertyExifDictionary] = exif
        }
        var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation] = 1
        kept[kCGImagePropertyTIFFDictionary] = tiff
        kept[kCGImagePropertyOrientation] = 1
        return kept
    }

    // MARK: Files

    static func uniqueURL(in directory: URL, name: String, fileExtension: String) -> URL {
        let stem = TemporaryFiles.safeFileName(name)
        var candidate = directory.appendingPathComponent(stem).appendingPathExtension(fileExtension)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem)-\(counter)").appendingPathExtension(fileExtension)
            counter += 1
        }
        return candidate
    }

    private static func checkCancellation() throws {
        if Task.isCancelled { throw ImageProcessingError.cancelled }
    }
}
