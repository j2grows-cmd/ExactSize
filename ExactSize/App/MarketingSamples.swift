#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Deterministic landscape photos for the App Store marketing captures
/// (`-J2SeedMarketing hero|batch`, DEBUG builds only; see
/// `scripts/marketing/README.md`). The existing `SampleImages` stay as they
/// are because the functional UI tests depend on them.
///
/// - `hero`: one 3024 × 4032 JPEG whose file size is tuned to show as
///   "4.8 MB" (4.76–4.84 MB), so screenshot 1 can show a real 4.8 MB → ~200 KB run.
/// - `batch`: six different 12-megapixel-class JPEGs for the batch results shot.
enum MarketingSamples {
    enum SampleSet: String {
        case hero, batch
    }

    /// Bytes that `ByteCountText` shows as "4.8 MB", with a margin either side.
    static let heroSizeRange = 4_760_000...4_840_000

    static func make(_ set: SampleSet) -> [ImportedImage] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ExactSizeMarketing", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let specs: [(name: String, scene: Scene, width: Int, height: Int)]
        switch set {
        case .hero:
            specs = [("Lakeside-Sunset.jpg", .sunset, 3024, 4032)]
        case .batch:
            specs = [
                ("Lakeside-Sunset.jpg", .sunset, 3024, 4032),
                ("Alpine-Lake.jpg", .alpine, 4032, 3024),
                ("Desert-Dusk.jpg", .desert, 3024, 4032),
                ("Pine-Forest.jpg", .forest, 3000, 4000),
                ("Harbour-Dawn.jpg", .dawn, 4032, 3024),
                ("Starry-Ridge.jpg", .twilight, 2268, 3024)
            ]
        }

        var images: [ImportedImage] = []
        for (index, spec) in specs.enumerated() {
            guard let base = render(spec.scene, width: spec.width, height: spec.height, seed: UInt64(index + 7)) else { continue }
            let data: Data?
            if set == .hero {
                data = tunedJPEG(base, sizeRange: heroSizeRange, seed: UInt64(index + 101))
            } else {
                data = grained(base, strength: 7, seed: UInt64(index + 101)).flatMap { jpeg($0, quality: 0.9) }
            }
            let url = directory.appendingPathComponent(spec.name)
            guard let data, (try? data.write(to: url)) != nil,
                  let imported = try? WorkingFiles.importCopy(of: url, originalName: spec.name) else { continue }
            images.append(imported)
        }
        return images
    }

    // MARK: File size tuning

    /// Film grain is the knob: JPEG size grows smoothly with grain strength,
    /// unlike quality, which moves in coarse steps. Tries a few qualities in
    /// case the grain range can't reach the size at the first one.
    static func tunedJPEG(_ base: RGBABitmap, sizeRange: ClosedRange<Int>, seed: UInt64) -> Data? {
        var closest: Data?
        func consider(_ data: Data) {
            let middle = (sizeRange.lowerBound + sizeRange.upperBound) / 2
            if closest == nil || abs(data.count - middle) < abs(closest!.count - middle) { closest = data }
        }
        for quality in [0.92, 0.97, 0.85, 1.0, 0.75] {
            var low = 0.0, high = 28.0
            for _ in 0..<12 {
                let strength = (low + high) / 2
                guard let image = grained(base, strength: strength, seed: seed), let data = jpeg(image, quality: quality) else { return closest }
                consider(data)
                if sizeRange.contains(data.count) { return data }
                if data.count < sizeRange.lowerBound { low = strength } else { high = strength }
                if high - low < 0.01 { break }
            }
        }
        return closest
    }

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: Bitmaps

    /// Raw sRGB pixels, so grain can be re-applied to the same scene.
    struct RGBABitmap {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let bytes: [UInt8]
    }

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    @_optimize(speed)
    static func grained(_ base: RGBABitmap, strength: Double, seed: UInt64) -> CGImage? {
        guard let context = makeContext(width: base.width, height: base.height), let data = context.data,
              context.bytesPerRow == base.bytesPerRow else { return nil }
        let count = base.bytesPerRow * base.height
        let pixels = data.bindMemory(to: UInt8.self, capacity: count)
        base.bytes.withUnsafeBufferPointer { source in
            pixels.update(from: source.baseAddress!, count: count)
        }
        var generator = SeededGenerator(seed: seed)
        let scale = strength / 127.5
        var index = 0
        while index < count {
            let random = generator.next()
            // Mostly luminance grain with a little colour, like a phone sensor.
            let luma = (Double(random & 0xFF) - 127.5) * scale
            let chroma = scale * 0.35
            let r = luma + (Double((random >> 8) & 0xFF) - 127.5) * chroma
            let g = luma + (Double((random >> 16) & 0xFF) - 127.5) * chroma
            let b = luma + (Double((random >> 24) & 0xFF) - 127.5) * chroma
            pixels[index] = clamp(Double(pixels[index]) + r)
            pixels[index + 1] = clamp(Double(pixels[index + 1]) + g)
            pixels[index + 2] = clamp(Double(pixels[index + 2]) + b)
            index += 4
        }
        return context.makeImage()
    }

    @inline(__always)
    private static func clamp(_ value: Double) -> UInt8 {
        UInt8(max(0, min(255, value.rounded())))
    }

    // MARK: Scenes

    struct Scene {
        typealias RGB = (Double, Double, Double)
        let sky: [RGB]          // top, middle, horizon
        let sun: RGB
        let mountains: [RGB]    // far to near
        let water: RGB?         // nil: no lake
        let trees: Bool
        let stars: Bool
        let sunX: Double, sunY: Double, sunRadius: Double

        static let sunset = Scene(sky: [(0.12, 0.11, 0.36), (0.45, 0.28, 0.62), (0.99, 0.64, 0.36)], sun: (1.0, 0.84, 0.5),
                                  mountains: [(0.58, 0.36, 0.58), (0.40, 0.24, 0.50), (0.23, 0.15, 0.38), (0.09, 0.07, 0.20)],
                                  water: (0.32, 0.22, 0.48), trees: true, stars: false, sunX: 0.64, sunY: 0.21, sunRadius: 0.07)
        static let alpine = Scene(sky: [(0.16, 0.42, 0.80), (0.45, 0.68, 0.92), (0.85, 0.92, 0.98)], sun: (1, 1, 0.95),
                                  mountains: [(0.72, 0.80, 0.90), (0.47, 0.57, 0.72), (0.20, 0.36, 0.40), (0.07, 0.20, 0.16)],
                                  water: (0.18, 0.45, 0.62), trees: true, stars: false, sunX: 0.25, sunY: 0.33, sunRadius: 0.05)
        static let desert = Scene(sky: [(0.25, 0.18, 0.45), (0.86, 0.46, 0.42), (1.0, 0.76, 0.47)], sun: (1, 0.9, 0.62),
                                  mountains: [(0.82, 0.52, 0.44), (0.67, 0.37, 0.31), (0.49, 0.25, 0.22), (0.27, 0.13, 0.14)],
                                  water: nil, trees: false, stars: false, sunX: 0.36, sunY: 0.30, sunRadius: 0.07)
        static let forest = Scene(sky: [(0.38, 0.58, 0.78), (0.70, 0.80, 0.86), (0.93, 0.93, 0.86)], sun: (1, 1, 0.9),
                                  mountains: [(0.58, 0.67, 0.68), (0.37, 0.51, 0.47), (0.18, 0.34, 0.27), (0.05, 0.17, 0.11)],
                                  water: nil, trees: true, stars: false, sunX: 0.72, sunY: 0.40, sunRadius: 0.05)
        static let dawn = Scene(sky: [(0.36, 0.52, 0.82), (0.88, 0.67, 0.78), (1.0, 0.87, 0.73)], sun: (1, 0.96, 0.86),
                                mountains: [(0.64, 0.63, 0.79), (0.48, 0.49, 0.67), (0.32, 0.34, 0.52), (0.15, 0.17, 0.29)],
                                water: (0.58, 0.62, 0.80), trees: false, stars: false, sunX: 0.5, sunY: 0.17, sunRadius: 0.06)
        static let twilight = Scene(sky: [(0.03, 0.04, 0.14), (0.15, 0.16, 0.42), (0.50, 0.42, 0.72)], sun: (0.95, 0.95, 1.0),
                                    mountains: [(0.30, 0.28, 0.52), (0.19, 0.18, 0.38), (0.10, 0.10, 0.25), (0.03, 0.03, 0.10)],
                                    water: nil, trees: true, stars: true, sunX: 0.7, sunY: 0.45, sunRadius: 0.035)
    }

    private static func color(_ c: Scene.RGB, _ alpha: Double = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [c.0, c.1, c.2, alpha])!
    }

    private static func mix(_ a: Scene.RGB, _ b: Scene.RGB, _ t: Double) -> Scene.RGB {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }

    private static func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
    }

    private static func fill(_ context: CGContext, _ points: [CGPoint], _ color: CGColor) {
        guard let first = points.first else { return }
        let path = CGMutablePath()
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }

    /// Layered mountains, an optional lake with reflections, sun or moon,
    /// stars and pine silhouettes. Drawn with a top-left origin.
    static func render(_ scene: Scene, width: Int, height: Int, seed: UInt64) -> RGBABitmap? {
        guard let context = makeContext(width: width, height: height) else { return nil }
        let w = Double(width), h = Double(height)
        context.translateBy(x: 0, y: h)
        context.scaleBy(x: 1, y: -1)
        var generator = SeededGenerator(seed: seed)
        func random(_ range: ClosedRange<Double> = 0...1) -> Double { Double.random(in: range, using: &generator) }
        let lake = scene.water != nil
        let horizon = h * (lake ? 0.58 : 0.62)

        // Sky (continues below the horizon in the horizon colour).
        context.drawLinearGradient(gradient(scene.sky.map { color($0) }, [0, 0.55, 1]),
                                   start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: horizon),
                                   options: [.drawsAfterEndLocation])
        if scene.stars {
            for _ in 0..<900 {
                let x = random(0...w), y = random(0...(horizon * 0.8)), r = random(0.6...1.8) * w / 1000
                context.setFillColor(CGColor(gray: 1, alpha: random(0.35...0.9)))
                context.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
        let sunX = scene.sunX * w, sunY = horizon - scene.sunY * h, sunR = scene.sunRadius * w
        context.drawRadialGradient(gradient([color(scene.sun, 0.42), color(scene.sun, 0.12), color(scene.sun, 0)], [0, 0.35, 1]),
                                   startCenter: CGPoint(x: sunX, y: sunY), startRadius: sunR,
                                   endCenter: CGPoint(x: sunX, y: sunY), endRadius: sunR * 11, options: [])
        context.setFillColor(color(scene.sun))
        context.fillEllipse(in: CGRect(x: sunX - sunR, y: sunY - sunR, width: sunR * 2, height: sunR * 2))

        var ridges: [([CGPoint], Scene.RGB)] = []
        for (index, shade) in scene.mountains.enumerated() {
            let i = Double(index)
            let base = lake ? horizon - h * (0.17 - 0.04 * i) : h * (0.40 + 0.15 * i)
            let amplitude = lake ? h * (0.10 - 0.015 * i) : h * (0.11 - 0.01 * i)
            let f1 = random(1.2...2.4) * .pi / w * 2, f2 = random(3...6) * .pi / w * 2
            let p1 = random(0...6), p2 = random(0...6)
            var points: [CGPoint] = []
            let steps = 480
            for k in 0...steps {
                let x = w * Double(k) / Double(steps)
                let v = 0.65 * (1 - abs(sin(f1 * x + p1))) + 0.25 * (0.5 + 0.5 * sin(f2 * x + p2)) + 0.1 * random()
                points.append(CGPoint(x: x, y: base - amplitude * v + amplitude * 0.4))
            }
            ridges.append((points, shade))
            let bottom = lake ? horizon : h
            fill(context, points + [CGPoint(x: w, y: bottom), CGPoint(x: 0, y: bottom)], color(shade))
        }

        var treeline: [CGPoint]
        if let water = scene.water {
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: horizon, width: w, height: h - horizon))
            context.drawLinearGradient(gradient([color(mix(scene.sky[2], water, 0.55)), color(mix(water, (0, 0, 0), 0.55))], [0, 1]),
                                       start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: h), options: [])
            for (points, shade) in ridges {
                let mirrored = points.map { CGPoint(x: $0.x, y: horizon + (horizon - $0.y) * 0.7) }
                fill(context, mirrored + [CGPoint(x: w, y: horizon), CGPoint(x: 0, y: horizon)], color(mix(shade, water, 0.5), 0.55))
            }
            context.drawLinearGradient(gradient([color(water, 0.25), color(mix(water, (0, 0, 0), 0.5), 0.85)], [0, 1]),
                                       start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: h), options: [])
            for _ in 0..<160 {
                let t = pow(random(), 1.6)
                let y = horizon + (h - horizon) * 0.75 * t + 1
                let half = sunR * (1.6 - 1.2 * t) * random(0.2...1.0)
                let offset = random(-0.4...0.4) * sunR
                let rect = CGRect(x: sunX + offset - half, y: y, width: half * 2, height: h * 0.0025)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: h * 0.001, cornerHeight: h * 0.001, transform: nil))
                context.setFillColor(color(scene.sun, 0.45 * (1 - t)))
                context.fillPath()
            }
            context.restoreGState()
            treeline = (0...120).map { (k: Int) -> CGPoint in
                let x = w * Double(k) / 120
                return CGPoint(x: x, y: h - h * 0.07 - h * 0.05 * max(0, sin(Double(k) / 120 * .pi * 1.2 + 0.3)))
            }
            fill(context, treeline + [CGPoint(x: w, y: h), CGPoint(x: 0, y: h)], color(mix(scene.mountains[3], (0, 0, 0), 0.4)))
        } else {
            treeline = ridges.last?.0 ?? []
            context.drawLinearGradient(gradient([CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.35)], [0, 1]),
                                       start: CGPoint(x: 0, y: h * 0.6), end: CGPoint(x: 0, y: h), options: [])
        }

        if scene.trees, !treeline.isEmpty {
            let dark = color(mix(scene.mountains[3], (0, 0, 0), 0.45))
            for _ in 0..<34 {
                let x = random(0...w)
                let treeHeight = random(0.08...0.2) * h * (lake ? 0.7 : 1)
                if lake && !(x < w * 0.38 || x > w * 0.85) { continue }
                let index = min(treeline.count - 1, Int(x / w * Double(treeline.count - 1)))
                let bottom = treeline[index].y + h * 0.01
                for tier in 0..<4 {
                    let t = Double(tier)
                    let half = treeHeight * 0.22 * (1 - t * 0.2)
                    let top = bottom - treeHeight * (0.45 + 0.18 * t)
                    let base = bottom - treeHeight * 0.28 * t
                    fill(context, [CGPoint(x: x - half, y: base), CGPoint(x: x, y: top), CGPoint(x: x + half, y: base)], dark)
                }
                context.setFillColor(dark)
                context.fill(CGRect(x: x - treeHeight * 0.015, y: bottom - treeHeight * 0.05, width: treeHeight * 0.03, height: treeHeight * 0.05))
            }
        }

        guard let data = context.data else { return nil }
        let count = context.bytesPerRow * height
        let bytes = Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count))
        return RGBABitmap(width: width, height: height, bytesPerRow: context.bytesPerRow, bytes: bytes)
    }
}
#endif
