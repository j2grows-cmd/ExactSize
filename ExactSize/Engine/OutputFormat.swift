import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The formats ExactSize can write.
enum OutputFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case jpeg
    case png
    case heic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        }
    }

    var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        }
    }

    /// Lossy formats are compressed by adjusting quality; PNG is lossless and
    /// can only be made smaller by reducing its dimensions.
    var isLossy: Bool { self != .png }

    /// Only PNG output keeps transparency. JPEG has no alpha channel, and
    /// ExactSize flattens HEIC too so the result looks the same on every
    /// website and device that accepts it.
    var keepsTransparency: Bool { self == .png }

    /// One-line guidance shown under the format picker.
    var explanation: String {
        switch self {
        case .jpeg:
            return "Accepted almost everywhere and the best choice for hitting a file-size limit. JPEG has no transparency: transparent areas become white."
        case .png:
            return "Lossless and keeps transparency, but photos are large. To meet a size limit ExactSize can only reduce the dimensions."
        case .heic:
            return "Smaller than JPEG at the same quality, but many websites don't accept it. Transparent areas become white."
        }
    }

    /// True when this device's ImageIO can encode the format. HEIC encoding
    /// needs hardware support, so it's checked at run time.
    var isSupportedForEncoding: Bool {
        Self.encodableTypeIdentifiers.contains(utType.identifier)
    }

    private static let encodableTypeIdentifiers: Set<String> = {
        let identifiers = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return Set(identifiers)
    }()

    static var available: [OutputFormat] { allCases.filter(\.isSupportedForEncoding) }
}

/// Short, familiar names for source formats ("HEIC", "PNG"…).
enum FormatNames {
    static func shortName(for typeIdentifier: String?) -> String {
        guard let typeIdentifier, let type = UTType(typeIdentifier) else { return "Image" }
        let known: [(UTType, String)] = [
            (.jpeg, "JPEG"), (.png, "PNG"), (.heic, "HEIC"), (.heif, "HEIF"), (.tiff, "TIFF"),
            (.gif, "GIF"), (.bmp, "BMP"), (.webP, "WebP"), (.rawImage, "RAW")
        ]
        for (candidate, name) in known where type == candidate || type.conforms(to: candidate) {
            return name
        }
        return type.preferredFilenameExtension?.uppercased() ?? "Image"
    }
}
