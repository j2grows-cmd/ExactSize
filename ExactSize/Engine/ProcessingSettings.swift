import CoreGraphics
import Foundation
import J2Core

/// A maximum file size in bytes. Presets use decimal units (1 KB = 1,000
/// bytes), the stricter reading of a limit such as "max 100 KB": a file that
/// meets 100,000 bytes also meets 102,400.
struct SizeTarget: Hashable, Codable, Sendable, Identifiable {
    var bytes: Int

    var id: Int { bytes }

    static let presets: [SizeTarget] = [
        50_000, 100_000, 200_000, 500_000, 1_000_000, 2_000_000, 5_000_000
    ].map(SizeTarget.init(bytes:))

    /// The smallest target ExactSize accepts. Below this, even a tiny thumbnail
    /// plus the format's headers rarely fits.
    static let minimumBytes = 5_000
    static let maximumBytes = 100_000_000

    var label: String { ByteCountText.string(bytes) }
}

/// How the output's pixel dimensions are chosen.
enum ResizeMode: Hashable, Codable, Sendable {
    /// Keep the original dimensions (they may still be reduced to meet a size target).
    case original
    /// Scale both sides by a percentage, 1–400.
    case percentage(Double)
    /// An exact width and height. With `.fit` the image is scaled to fit inside
    /// the box (preserving its aspect ratio, so one side may be shorter).
    /// With `.crop` the image fills the box exactly and the overflow is
    /// trimmed equally from both sides.
    case exact(width: Int, height: Int, fit: FitMode)
}

enum FitMode: String, Hashable, Codable, Sendable, CaseIterable, Identifiable {
    case fit
    case crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "Fit"
        case .crop: return "Crop to fill"
        }
    }
}

/// Everything that controls processing. Shared by every image in a batch.
struct ProcessingSettings: Hashable, Codable, Sendable {
    var target: SizeTarget? = SizeTarget(bytes: 500_000)
    var resize: ResizeMode = .original
    var format: OutputFormat = .jpeg
    var preventUpscaling = true
    var removeMetadata = true

    static let largestDimension = 16_000
}

/// Common dimension presets. Each one is a box; most are used with `.fit`.
struct DimensionPreset: Identifiable, Hashable, Sendable {
    var name: String
    var width: Int
    var height: Int
    var fit: FitMode

    var id: String { name }
    var detail: String { "\(width) × \(height)" }

    static let all: [DimensionPreset] = [
        DimensionPreset(name: "Passport / ID (600 × 600)", width: 600, height: 600, fit: .crop),
        DimensionPreset(name: "Profile photo (400 × 400)", width: 400, height: 400, fit: .crop),
        DimensionPreset(name: "Email friendly (1024 px)", width: 1024, height: 1024, fit: .fit),
        DimensionPreset(name: "Web (1600 px)", width: 1600, height: 1600, fit: .fit),
        DimensionPreset(name: "HD (1920 × 1080)", width: 1920, height: 1080, fit: .fit),
        DimensionPreset(name: "Full HD square (1080 × 1080)", width: 1080, height: 1080, fit: .crop),
        DimensionPreset(name: "4K (3840 × 2160)", width: 3840, height: 2160, fit: .fit)
    ]
}

// MARK: - Geometry

/// The pure layout maths behind resizing. Kept free of ImageIO so it can be
/// tested exhaustively.
struct ResizePlan: Equatable, Sendable {
    /// The output canvas in pixels.
    var canvas: PixelSize
    /// The size the (oriented) source is scaled to before being placed on the
    /// canvas. Larger than `canvas` on one axis when cropping.
    var scaledSource: PixelSize
    /// True when the request asked for more pixels than the source has and
    /// `preventUpscaling` held it back.
    var upscalingPrevented: Bool

    var isCropping: Bool { scaledSource != canvas }
}

struct PixelSize: Hashable, Codable, Sendable, CustomStringConvertible {
    var width: Int
    var height: Int

    init(width: Int, height: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
    }

    var pixelCount: Int { width * height }
    var longestSide: Int { max(width, height) }
    var aspectRatio: Double { Double(width) / Double(height) }
    var description: String { "\(width) × \(height)" }

    func scaled(by factor: Double) -> PixelSize {
        PixelSize(width: Int((Double(width) * factor).rounded()), height: Int((Double(height) * factor).rounded()))
    }
}

enum ResizeGeometry {
    /// Plans the output for `source` (already orientation-corrected).
    static func plan(source: PixelSize, mode: ResizeMode, preventUpscaling: Bool) -> ResizePlan {
        switch mode {
        case .original:
            return ResizePlan(canvas: source, scaledSource: source, upscalingPrevented: false)

        case .percentage(let percent):
            var factor = max(0.0001, percent / 100)
            var prevented = false
            if preventUpscaling && factor > 1 {
                factor = 1
                prevented = true
            }
            let size = clamp(source.scaled(by: factor))
            return ResizePlan(canvas: size, scaledSource: size, upscalingPrevented: prevented)

        case let .exact(width, height, fit):
            let box = PixelSize(width: width, height: height)
            let widthScale = Double(box.width) / Double(source.width)
            let heightScale = Double(box.height) / Double(source.height)
            switch fit {
            case .fit:
                var factor = min(widthScale, heightScale)
                var prevented = false
                if preventUpscaling && factor > 1 {
                    factor = 1
                    prevented = true
                }
                // Round the long side to the box exactly when it's the limiting one,
                // so a 4000 × 3000 photo fitted to 1000 × 1000 is exactly 1000 × 750.
                let size: PixelSize
                if !prevented && widthScale <= heightScale {
                    size = PixelSize(width: box.width, height: Int((Double(source.height) * factor).rounded()))
                } else if !prevented {
                    size = PixelSize(width: Int((Double(source.width) * factor).rounded()), height: box.height)
                } else {
                    size = source
                }
                let clamped = clamp(size)
                return ResizePlan(canvas: clamped, scaledSource: clamped, upscalingPrevented: prevented)

            case .crop:
                var canvas = box
                var factor = max(widthScale, heightScale)
                var prevented = false
                if preventUpscaling && factor > 1 {
                    // Keep the requested aspect ratio, but at the largest size the
                    // source can fill without being enlarged.
                    prevented = true
                    let boxRatio = box.aspectRatio
                    if source.aspectRatio > boxRatio {
                        canvas = PixelSize(width: Int((Double(source.height) * boxRatio).rounded()), height: source.height)
                    } else {
                        canvas = PixelSize(width: source.width, height: Int((Double(source.width) / boxRatio).rounded()))
                    }
                    canvas = PixelSize(width: min(canvas.width, source.width), height: min(canvas.height, source.height))
                    factor = max(Double(canvas.width) / Double(source.width), Double(canvas.height) / Double(source.height))
                }
                canvas = clamp(canvas)
                let scaled = PixelSize(
                    width: max(canvas.width, Int((Double(source.width) * factor).rounded())),
                    height: max(canvas.height, Int((Double(source.height) * factor).rounded()))
                )
                return ResizePlan(canvas: canvas, scaledSource: scaled, upscalingPrevented: prevented)
            }
        }
    }

    /// The other side of an aspect-locked edit, e.g. width 1000 for a 4000 × 3000
    /// photo gives height 750.
    static func lockedHeight(forWidth width: Int, source: PixelSize) -> Int {
        max(1, Int((Double(width) / source.aspectRatio).rounded()))
    }

    static func lockedWidth(forHeight height: Int, source: PixelSize) -> Int {
        max(1, Int((Double(height) * source.aspectRatio).rounded()))
    }

    private static func clamp(_ size: PixelSize) -> PixelSize {
        let limit = ProcessingSettings.largestDimension
        guard size.longestSide > limit else { return size }
        return size.scaled(by: Double(limit) / Double(size.longestSide))
    }
}

// MARK: - Byte counts

enum ByteCountText {
    /// Decimal units (KB = 1,000 bytes), matching how upload limits are written.
    static func string(_ bytes: Int) -> String {
        let value = Double(bytes)
        if bytes < 1_000 { return "\(bytes) bytes" }
        if bytes < 1_000_000 { return format(value / 1_000, unit: "KB") }
        return format(value / 1_000_000, unit: "MB")
    }

    private static func format(_ value: Double, unit: String) -> String {
        let places = value >= 100 || value.rounded() == value ? 0 : 1
        let formatted = String(format: "%.\(places)f", value)
        return "\(formatted) \(unit)"
    }

    /// Parses a custom size typed by the user, e.g. "250" with unit KB.
    static func bytes(from text: String, unit: SizeUnit) -> Int? {
        guard let value = try? NumberInput.parse(text), value > 0 else { return nil }
        let bytes = (value * Double(unit.multiplier)).rounded(.down)
        guard bytes.isFinite, bytes <= Double(SizeTarget.maximumBytes) else { return nil }
        return Int(bytes)
    }

    /// Percentage saved, e.g. 82 for a 5 MB photo reduced to 900 KB. Negative
    /// when the output is larger.
    static func percentSaved(original: Int, result: Int) -> Int {
        guard original > 0 else { return 0 }
        return Int((Double(original - result) / Double(original) * 100).rounded())
    }
}

enum SizeUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case kb = "KB"
    case mb = "MB"

    var id: String { rawValue }
    var multiplier: Int { self == .kb ? 1_000 : 1_000_000 }
}
