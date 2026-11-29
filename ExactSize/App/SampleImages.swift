#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generated sample photos for UI tests and screenshots (`-J2SeedDemoData`,
/// DEBUG builds only). The Photos picker runs out of process and can't be
/// scripted reliably, so tests start from these instead.
enum SampleImages {
    static func make() -> [ImportedImage] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ExactSizeSamples", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let specs: [(String, Int, Int, UTType, Bool)] = [
            ("Mountain-Lake.jpg", 2268, 3024, .jpeg, false),
            ("Passport-Photo.jpg", 1800, 2400, .jpeg, false),
            ("Logo-Transparent.png", 1200, 1200, .png, true)
        ]
        var images: [ImportedImage] = []
        for (index, spec) in specs.enumerated() {
            let url = directory.appendingPathComponent(spec.0)
            guard let image = scene(width: spec.1, height: spec.2, seed: index, transparent: spec.4),
                  write(image, to: url, type: spec.3),
                  let imported = try? WorkingFiles.importCopy(of: url, originalName: spec.0) else { continue }
            images.append(imported)
        }
        try? FileManager.default.removeItem(at: directory)
        return images
    }

    /// A photo-like scene: sky gradient, hills and fine texture, so
    /// compression behaves as it would on a real photograph.
    static func scene(width: Int, height: Int, seed: Int, transparent: Bool) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        var generator = SeededGenerator(seed: UInt64(seed + 1))
        if transparent {
            context.clear(CGRect(x: 0, y: 0, width: w, height: h))
            context.setFillColor(CGColor(red: 0.31, green: 0.27, blue: 0.9, alpha: 1))
            context.fillEllipse(in: CGRect(x: w * 0.15, y: h * 0.15, width: w * 0.7, height: h * 0.7))
            // An amber disc inside the indigo one: a sticker-like graphic with
            // transparency (no letter-like shapes for the audit's text detection).
            context.setFillColor(CGColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1))
            context.fillEllipse(in: CGRect(x: w * 0.35, y: h * 0.35, width: w * 0.3, height: h * 0.3))
            return context.makeImage()
        }
        let colors = [CGColor(red: 0.18, green: 0.2, blue: 0.55, alpha: 1), CGColor(red: 0.95, green: 0.62, blue: 0.45, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: h * 0.35), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        }
        for layer in 0..<4 {
            let base = h * (0.45 - CGFloat(layer) * 0.1)
            context.setFillColor(CGColor(red: 0.1 + 0.08 * CGFloat(layer), green: 0.25 + 0.1 * CGFloat(layer), blue: 0.3, alpha: 1))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: base))
            var x: CGFloat = 0
            while x <= w {
                path.addLine(to: CGPoint(x: x, y: base + CGFloat.random(in: -h * 0.04...h * 0.04, using: &generator)))
                x += w / 24
            }
            path.addLine(to: CGPoint(x: w, y: 0))
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()
        }
        // Texture: many small soft dots, like foliage and grain.
        for _ in 0..<6000 {
            let size = CGFloat.random(in: 2...max(3, w / 300), using: &generator)
            let x = CGFloat.random(in: 0...w, using: &generator)
            let y = CGFloat.random(in: 0...(h * 0.5), using: &generator)
            let red = CGFloat.random(in: 0...0.4, using: &generator)
            let green = CGFloat.random(in: 0.3...0.7, using: &generator)
            let blue = CGFloat.random(in: 0...0.4, using: &generator)
            context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 0.6))
            context.fillEllipse(in: CGRect(x: x, y: y, width: size, height: size))
        }
        return context.makeImage()
    }

    @discardableResult
    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double = 0.92, properties: [CFString: Any] = [:]) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}

/// Deterministic random numbers so samples (and screenshots) are identical every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
#endif
