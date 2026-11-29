import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ExactSize

func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ExactSizeTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

enum TestImages {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A hard-to-compress, photo-like image: a gradient overlaid with tiled
    /// random noise and shapes. Deterministic for a given seed.
    static func noisy(width: Int, height: Int, seed: UInt64 = 1, alpha: Bool = false) -> CGImage {
        var generator = SeededGenerator(seed: seed)
        let tileSize = 96
        let tileContext = CGContext(data: nil, width: tileSize, height: tileSize, bitsPerComponent: 8, bytesPerRow: tileSize * 4,
                                    space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let tilePixels = tileContext.data!.bindMemory(to: UInt8.self, capacity: tileSize * tileSize * 4)
        for i in stride(from: 0, to: tileSize * tileSize * 4, by: 4) {
            tilePixels[i] = UInt8.random(in: 0...255, using: &generator)
            tilePixels[i + 1] = UInt8.random(in: 0...255, using: &generator)
            tilePixels[i + 2] = UInt8.random(in: 0...255, using: &generator)
            tilePixels[i + 3] = 255
        }
        let tile = tileContext.makeImage()!

        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue)!
        let colors = [CGColor(red: 0.2, green: 0.3, blue: 0.8, alpha: 1), CGColor(red: 0.9, green: 0.6, blue: 0.3, alpha: 1)] as CFArray
        let gradient = CGGradient(colorsSpace: sRGB, colors: colors, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        context.setAlpha(0.35)
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                context.draw(tile, in: CGRect(x: x, y: y, width: tileSize, height: tileSize))
                x += tileSize
            }
            y += tileSize
        }
        context.setAlpha(1)
        for _ in 0..<200 {
            let w = CGFloat.random(in: 10...CGFloat(max(11, width / 8)), using: &generator)
            let px = CGFloat.random(in: 0...CGFloat(width), using: &generator)
            let py = CGFloat.random(in: 0...CGFloat(height), using: &generator)
            let shade = CGFloat.random(in: 0...1, using: &generator)
            context.setFillColor(CGColor(red: shade, green: 1 - shade, blue: 0.5, alpha: 0.8))
            context.fillEllipse(in: CGRect(x: px, y: py, width: w, height: w * 0.7))
        }
        if alpha {
            // Transparent corners and a transparent band across the middle.
            context.clear(CGRect(x: 0, y: 0, width: width / 4, height: height / 4))
            context.clear(CGRect(x: 0, y: height / 2 - 5, width: width, height: 10))
        }
        return context.makeImage()!
    }

    /// Left half pure red, right half pure blue (in stored pixel order).
    static func split(width: Int, height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    @discardableResult
    static func write(_ image: CGImage, type: UTType, to url: URL, quality: Double = 0.92,
                      properties: [CFString: Any] = [:]) throws -> URL {
        guard SampleImages.write(image, to: url, type: type, quality: quality, properties: properties) else {
            throw XCTSkip("This runtime can't encode \(type.identifier)")
        }
        return url
    }

    static func importImage(_ image: CGImage, type: UTType, name: String, in directory: URL,
                            properties: [CFString: Any] = [:], quality: Double = 0.92) throws -> ImportedImage {
        let url = directory.appendingPathComponent(name)
        try write(image, type: type, to: url, quality: quality, properties: properties)
        let info = try ImageInspector.inspect(url)
        return ImportedImage(id: UUID(), url: url, originalName: name, info: info)
    }

    static func properties(of url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [:] }
        return properties
    }

    static func typeIdentifier(of url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceGetType(source) as String?
    }

    /// Decodes with orientation applied, as a viewer would show it.
    static func decodeDisplayed(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 100_000
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// RGBA of one pixel, with (0, 0) at the top left.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: sRGB,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setBlendMode(.copy)
        // CG's origin is bottom-left: shift so the requested top-left pixel lands on (0, 0).
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        let data = context.data!.bindMemory(to: UInt8.self, capacity: 4)
        return (data[0], data[1], data[2], data[3])
    }

    static func fileSize(_ url: URL) throws -> Int {
        try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1
    }
}

/// Peak memory footprint while `body` runs, sampled every 2 ms.
final class FootprintSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: UInt64 = 0
    private var running = true

    static func current() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    static func peakDuring(_ body: () throws -> Void) rethrows -> (baseline: UInt64, peak: UInt64) {
        let sampler = FootprintSampler()
        let baseline = current()
        sampler.peak = baseline
        let thread = Thread {
            while true {
                sampler.lock.lock()
                let keepGoing = sampler.running
                sampler.peak = max(sampler.peak, FootprintSampler.current())
                sampler.lock.unlock()
                if !keepGoing { break }
                usleep(2_000)
            }
        }
        thread.start()
        defer {
            sampler.lock.lock()
            sampler.running = false
            sampler.lock.unlock()
        }
        try body()
        sampler.lock.lock()
        sampler.peak = max(sampler.peak, current())
        let peak = sampler.peak
        sampler.lock.unlock()
        return (baseline, peak)
    }
}
