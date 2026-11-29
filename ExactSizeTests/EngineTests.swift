import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ExactSize

// MARK: - Geometry (pure)

final class ResizeGeometryTests: XCTestCase {
    private let landscape = PixelSize(width: 4000, height: 3000)
    private let portrait = PixelSize(width: 3000, height: 4000)

    func testOriginalKeepsSize() {
        let plan = ResizeGeometry.plan(source: landscape, mode: .original, preventUpscaling: true)
        XCTAssertEqual(plan.canvas, landscape)
        XCTAssertFalse(plan.isCropping)
    }

    func testFitPreservesAspectRatio() {
        XCTAssertEqual(ResizeGeometry.plan(source: landscape, mode: .exact(width: 1000, height: 1000, fit: .fit), preventUpscaling: true).canvas,
                       PixelSize(width: 1000, height: 750))
        XCTAssertEqual(ResizeGeometry.plan(source: portrait, mode: .exact(width: 1000, height: 1000, fit: .fit), preventUpscaling: true).canvas,
                       PixelSize(width: 750, height: 1000))
        XCTAssertEqual(ResizeGeometry.plan(source: landscape, mode: .exact(width: 1920, height: 1080, fit: .fit), preventUpscaling: true).canvas,
                       PixelSize(width: 1440, height: 1080))
    }

    func testFitAspectRatioAcrossManySizes() {
        var generator = SeededGenerator(seed: 7)
        for _ in 0..<500 {
            let source = PixelSize(width: Int.random(in: 50...9000, using: &generator), height: Int.random(in: 50...9000, using: &generator))
            let box = (Int.random(in: 20...4000, using: &generator), Int.random(in: 20...4000, using: &generator))
            let plan = ResizeGeometry.plan(source: source, mode: .exact(width: box.0, height: box.1, fit: .fit), preventUpscaling: false)
            XCTAssertLessThanOrEqual(plan.canvas.width, box.0)
            XCTAssertLessThanOrEqual(plan.canvas.height, box.1)
            // One side meets the box; the other follows the source's aspect ratio to the nearest pixel.
            if plan.canvas.width == box.0 {
                let expected = Double(source.height) * Double(box.0) / Double(source.width)
                XCTAssertLessThanOrEqual(abs(Double(plan.canvas.height) - expected), 1.0, "\(source) in \(box)")
            } else {
                XCTAssertEqual(plan.canvas.height, box.1, "\(source) in \(box)")
                let expected = Double(source.width) * Double(box.1) / Double(source.height)
                XCTAssertLessThanOrEqual(abs(Double(plan.canvas.width) - expected), 1.0, "\(source) in \(box)")
            }
        }
    }

    func testCropFillsBoxExactly() {
        let plan = ResizeGeometry.plan(source: landscape, mode: .exact(width: 1000, height: 1000, fit: .crop), preventUpscaling: true)
        XCTAssertEqual(plan.canvas, PixelSize(width: 1000, height: 1000))
        XCTAssertEqual(plan.scaledSource, PixelSize(width: 1333, height: 1000))
        XCTAssertTrue(plan.isCropping)
    }

    func testPercentage() {
        XCTAssertEqual(ResizeGeometry.plan(source: landscape, mode: .percentage(50), preventUpscaling: true).canvas, PixelSize(width: 2000, height: 1500))
        XCTAssertEqual(ResizeGeometry.plan(source: PixelSize(width: 3001, height: 2001), mode: .percentage(25), preventUpscaling: true).canvas,
                       PixelSize(width: 750, height: 500))
        XCTAssertEqual(ResizeGeometry.plan(source: PixelSize(width: 10, height: 10), mode: .percentage(5), preventUpscaling: true).canvas,
                       PixelSize(width: 1, height: 1), "never zero pixels")
    }

    func testUpscalingPrevention() {
        let small = PixelSize(width: 800, height: 600)
        let blocked = ResizeGeometry.plan(source: small, mode: .exact(width: 1600, height: 1600, fit: .fit), preventUpscaling: true)
        XCTAssertEqual(blocked.canvas, small)
        XCTAssertTrue(blocked.upscalingPrevented)
        let allowed = ResizeGeometry.plan(source: small, mode: .exact(width: 1600, height: 1600, fit: .fit), preventUpscaling: false)
        XCTAssertEqual(allowed.canvas, PixelSize(width: 1600, height: 1200))
        XCTAssertFalse(allowed.upscalingPrevented)

        XCTAssertEqual(ResizeGeometry.plan(source: small, mode: .percentage(150), preventUpscaling: true).canvas, small)
        XCTAssertEqual(ResizeGeometry.plan(source: small, mode: .percentage(150), preventUpscaling: false).canvas, PixelSize(width: 1200, height: 900))

        // Crop keeps the requested shape at the largest size the source fills.
        let crop = ResizeGeometry.plan(source: PixelSize(width: 1000, height: 800), mode: .exact(width: 2000, height: 2000, fit: .crop), preventUpscaling: true)
        XCTAssertEqual(crop.canvas, PixelSize(width: 800, height: 800))
        XCTAssertEqual(crop.scaledSource, PixelSize(width: 1000, height: 800))
        XCTAssertTrue(crop.upscalingPrevented)
    }

    func testAspectLockHelpers() {
        XCTAssertEqual(ResizeGeometry.lockedHeight(forWidth: 1000, source: landscape), 750)
        XCTAssertEqual(ResizeGeometry.lockedWidth(forHeight: 750, source: landscape), 1000)
        XCTAssertEqual(ResizeGeometry.lockedHeight(forWidth: 1, source: PixelSize(width: 4000, height: 10)), 1)
    }

    func testOutputIsClampedToLargestDimension() {
        let plan = ResizeGeometry.plan(source: PixelSize(width: 10_000, height: 5_000), mode: .percentage(400), preventUpscaling: false)
        XCTAssertEqual(plan.canvas.longestSide, ProcessingSettings.largestDimension)
    }
}

final class ByteCountTests: XCTestCase {
    func testPresetsMatchSpecification() {
        XCTAssertEqual(SizeTarget.presets.map(\.bytes), [50_000, 100_000, 200_000, 500_000, 1_000_000, 2_000_000, 5_000_000])
        XCTAssertEqual(SizeTarget.presets.map(\.label), ["50 KB", "100 KB", "200 KB", "500 KB", "1 MB", "2 MB", "5 MB"])
    }

    func testFormatting() {
        XCTAssertEqual(ByteCountText.string(999), "999 bytes")
        XCTAssertEqual(ByteCountText.string(48_200), "48.2 KB")
        XCTAssertEqual(ByteCountText.string(1_500_000), "1.5 MB")
        XCTAssertEqual(ByteCountText.string(250_400), "250 KB")
    }

    func testParsingCustomSizes() {
        XCTAssertEqual(ByteCountText.bytes(from: "250", unit: .kb), 250_000)
        XCTAssertEqual(ByteCountText.bytes(from: "1,5", unit: .mb), 1_500_000)
        XCTAssertEqual(ByteCountText.bytes(from: " 0.5 ", unit: .mb), 500_000)
        XCTAssertNil(ByteCountText.bytes(from: "abc", unit: .kb))
        XCTAssertNil(ByteCountText.bytes(from: "0", unit: .kb))
        XCTAssertNil(ByteCountText.bytes(from: "-5", unit: .kb))
        XCTAssertNil(ByteCountText.bytes(from: "999999", unit: .mb), "above the maximum")
    }

    func testPercentSaved() {
        XCTAssertEqual(ByteCountText.percentSaved(original: 1000, result: 250), 75)
        XCTAssertEqual(ByteCountText.percentSaved(original: 1000, result: 1500), -50)
        XCTAssertEqual(ByteCountText.percentSaved(original: 0, result: 10), 0)
    }

    func testSettingsRoundTrip() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ExactSizeTests-\(UUID().uuidString)"))
        var settings = ProcessingSettings()
        settings.target = SizeTarget(bytes: 123_000)
        settings.resize = .exact(width: 600, height: 400, fit: .crop)
        settings.format = .png
        settings.removeMetadata = false
        SettingsStore.save(settings, defaults: defaults)
        XCTAssertEqual(SettingsStore.load(defaults: defaults), settings)
    }
}

// MARK: - Inspection and formats

final class FormatTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws { directory = try temporaryDirectory() }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    func testReadsEverySupportedInputFormat() throws {
        let image = TestImages.noisy(width: 320, height: 200)
        let cases: [(UTType, String)] = [(.jpeg, "JPEG"), (.png, "PNG"), (.heic, "HEIC"), (.tiff, "TIFF"), (.gif, "GIF"), (.bmp, "BMP")]
        var tested: [String] = []
        for (type, name) in cases {
            let url = directory.appendingPathComponent("sample.\(type.preferredFilenameExtension ?? "img")")
            guard SampleImages.write(image, to: url, type: type) else { continue } // e.g. HEIC on a runtime without an encoder
            let info = try ImageInspector.inspect(url)
            XCTAssertEqual(info.pixelSize, PixelSize(width: 320, height: 200), name)
            XCTAssertEqual(info.formatName, name)
            XCTAssertEqual(info.fileSize, try TestImages.fileSize(url), name)
            tested.append(name)
        }
        print("FORMATS read: \(tested.joined(separator: ", "))")
        XCTAssertTrue(Set(tested).isSuperset(of: ["JPEG", "PNG", "TIFF", "GIF"]))
    }

    func testRejectsNonImages() throws {
        let url = directory.appendingPathComponent("notes.jpg")
        try Data("not an image".utf8).write(to: url)
        XCTAssertThrowsError(try ImageInspector.inspect(url)) { XCTAssertEqual($0 as? ImageProcessingError, .unreadable) }
        XCTAssertThrowsError(try WorkingFiles.importCopy(of: url))
    }

    func testWritesEveryAvailableOutputFormat() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 640, height: 480), type: .png, name: "source.png", in: directory)
        XCTAssertTrue(OutputFormat.available.contains(.jpeg))
        XCTAssertTrue(OutputFormat.available.contains(.png))
        print("FORMATS write: \(OutputFormat.available.map(\.displayName).joined(separator: ", "))")
        for format in OutputFormat.available {
            var settings = ProcessingSettings()
            settings.format = format
            settings.target = nil
            let output = try ImageProcessor.process(source.url, settings: settings, outputDirectory: directory, outputName: "out")
            XCTAssertEqual(TestImages.typeIdentifier(of: output.outputURL), format.utType.identifier)
            XCTAssertEqual(output.outputURL.pathExtension, format.fileExtension)
            XCTAssertEqual(output.pixelSize, PixelSize(width: 640, height: 480))
            XCTAssertEqual(output.byteCount, try TestImages.fileSize(output.outputURL))
        }
    }

    func testUnsupportedFormatFailsClearly() throws {
        guard !OutputFormat.heic.isSupportedForEncoding else { throw XCTSkip("HEIC is supported here") }
        let source = try TestImages.importImage(TestImages.noisy(width: 100, height: 100), type: .png, name: "a.png", in: directory)
        var settings = ProcessingSettings()
        settings.format = .heic
        XCTAssertThrowsError(try ImageProcessor.process(source.url, settings: settings, outputDirectory: directory, outputName: "x")) {
            XCTAssertEqual($0 as? ImageProcessingError, .formatUnsupported(.heic))
        }
    }
}

// MARK: - Target sizes (measured on the encoded file)

final class TargetSizeTests: XCTestCase {
    private var directory: URL!
    private var source: ImportedImage!

    override func setUpWithError() throws {
        directory = try temporaryDirectory()
        // A 12 MP noisy photo saved as PNG (about 20 MB): every target forces real work.
        source = try TestImages.importImage(TestImages.noisy(width: 4000, height: 3000), type: .png, name: "big.png", in: directory)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func run(_ bytes: Int?, format: OutputFormat = .jpeg, resize: ResizeMode = .original) throws -> ProcessedImage {
        var settings = ProcessingSettings()
        settings.target = bytes.map(SizeTarget.init(bytes:))
        settings.format = format
        settings.resize = resize
        return try ImageProcessor.process(source.url, settings: settings, outputDirectory: directory, outputName: "out")
    }

    func testEveryPresetIsMetByTheActualFile() throws {
        for preset in SizeTarget.presets {
            let output = try run(preset.bytes)
            let onDisk = try TestImages.fileSize(output.outputURL)
            print("TARGET \(preset.label): \(onDisk) bytes, \(output.pixelSize), quality \(output.quality ?? -1)")
            XCTAssertEqual(onDisk, output.byteCount, "reported size is the real file size")
            XCTAssertLessThanOrEqual(onDisk, preset.bytes, preset.label)
            // Quality-first: when quality had to be limited, the result should use
            // most of the allowance rather than undershoot wildly.
            if output.quality != ImageProcessor.maximumQuality {
                XCTAssertGreaterThan(onDisk, preset.bytes / 3, "\(preset.label) used too little of the limit")
            }
            _ = try ImageInspector.inspect(output.outputURL)
        }
    }

    func testQualityIsReducedBeforeDimensions() throws {
        // 2 MB is reachable at 4000 × 3000 by lowering quality alone.
        let output = try run(2_000_000)
        XCTAssertEqual(output.pixelSize, PixelSize(width: 4000, height: 3000))
        let quality = try XCTUnwrap(output.quality)
        XCTAssertGreaterThanOrEqual(quality, ImageProcessor.preferredMinimumQuality)
        XCTAssertFalse(output.notes.contains { $0.contains("Dimensions reduced") })
    }

    func testTightTargetReducesDimensionsAndSaysSo() throws {
        let output = try run(50_000)
        XCTAssertLessThan(output.pixelSize.width, 4000)
        XCTAssertEqual(Double(output.pixelSize.width) / Double(output.pixelSize.height), 4.0 / 3.0, accuracy: 0.01, "aspect ratio kept")
        XCTAssertTrue(output.notes.contains { $0.contains("Dimensions reduced") }, "\(output.notes)")
        XCTAssertGreaterThanOrEqual(output.quality ?? 0, ImageProcessor.preferredMinimumQuality)
    }

    func testVerySmallTargetStillMeasuredExactly() throws {
        let output = try run(SizeTarget.minimumBytes)
        XCTAssertLessThanOrEqual(try TestImages.fileSize(output.outputURL), SizeTarget.minimumBytes)
        XCTAssertGreaterThanOrEqual(output.pixelSize.longestSide, ImageProcessor.minimumLongestSide)
    }

    func testImpossibleTargetFailsExplicitly() throws {
        // A few hundred bytes is below JPEG's own headers for any usable image.
        XCTAssertThrowsError(try run(300)) { error in
            guard case let .targetUnreachable(target, smallest) = error as? ImageProcessingError else {
                return XCTFail("expected targetUnreachable, got \(error)")
            }
            XCTAssertEqual(target, 300)
            XCTAssertGreaterThan(smallest ?? 0, 300)
            XCTAssertTrue(error.localizedDescription.contains("can't be made smaller"))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("out") }, [],
                       "a failure leaves no output file")
    }

    func testVeryLargeTargetKeepsFullQualityAndSize() throws {
        let output = try run(100_000_000)
        XCTAssertEqual(output.pixelSize, PixelSize(width: 4000, height: 3000))
        XCTAssertEqual(output.quality, ImageProcessor.maximumQuality)
        XCTAssertTrue(output.notes.isEmpty, "\(output.notes)")
    }

    func testPNGTargetReducesDimensionsOnly() throws {
        let output = try run(500_000, format: .png)
        XCTAssertLessThanOrEqual(try TestImages.fileSize(output.outputURL), 500_000)
        XCTAssertNil(output.quality)
        XCTAssertLessThan(output.pixelSize.width, 4000)
        XCTAssertEqual(TestImages.typeIdentifier(of: output.outputURL), UTType.png.identifier)
    }

    func testHEICTarget() throws {
        guard OutputFormat.heic.isSupportedForEncoding else { throw XCTSkip("HEIC encoding isn't available on this runtime") }
        for bytes in [100_000, 1_000_000] {
            let output = try run(bytes, format: .heic)
            XCTAssertLessThanOrEqual(try TestImages.fileSize(output.outputURL), bytes)
            XCTAssertEqual(TestImages.typeIdentifier(of: output.outputURL), UTType.heic.identifier)
        }
    }

    func testTargetWithExactDimensions() throws {
        let output = try run(200_000, resize: .exact(width: 1200, height: 1200, fit: .crop))
        XCTAssertEqual(output.pixelSize, PixelSize(width: 1200, height: 1200))
        XCTAssertLessThanOrEqual(output.byteCount, 200_000)
    }

    func testReencodedJPEGNeverGrowsWithoutResizing() throws {
        let small = try TestImages.importImage(TestImages.noisy(width: 800, height: 600), type: .jpeg, name: "small.jpg", in: directory, quality: 0.6)
        var settings = ProcessingSettings()
        settings.target = SizeTarget(bytes: 5_000_000)
        settings.removeMetadata = true
        let output = try ImageProcessor.process(small.url, settings: settings, outputDirectory: directory, outputName: "regrow")
        XCTAssertLessThanOrEqual(output.byteCount, small.info.fileSize)
    }
}

// MARK: - Orientation, transparency, metadata

final class FidelityTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws { directory = try temporaryDirectory() }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func process(_ image: ImportedImage, _ configure: (inout ProcessingSettings) -> Void) throws -> ProcessedImage {
        var settings = ProcessingSettings()
        settings.target = nil
        configure(&settings)
        return try ImageProcessor.process(image.url, settings: settings, outputDirectory: directory, outputName: "out")
    }

    /// Stored 400 × 200 with EXIF orientation 6 (rotate 90° clockwise to view),
    /// so it displays as a 200 × 400 portrait with the red half on top.
    private func rotatedSource() throws -> ImportedImage {
        try TestImages.importImage(TestImages.split(width: 400, height: 200), type: .jpeg, name: "rotated.jpg", in: directory,
                                   properties: [kCGImagePropertyOrientation: 6])
    }

    func testOrientationIsAppliedToPixels() throws {
        let source = try rotatedSource()
        XCTAssertEqual(source.info.pixelSize, PixelSize(width: 200, height: 400), "inspection reports display size")
        for removeMetadata in [true, false] {
            let output = try process(source) { $0.removeMetadata = removeMetadata; $0.format = .png }
            XCTAssertEqual(output.pixelSize, PixelSize(width: 200, height: 400))
            let properties = TestImages.properties(of: output.outputURL)
            XCTAssertEqual((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1, 1, "orientation reset after rotating pixels")
            let decoded = try XCTUnwrap(TestImages.decodeDisplayed(output.outputURL))
            XCTAssertEqual(decoded.width, 200)
            XCTAssertEqual(decoded.height, 400)
            let top = TestImages.pixel(decoded, x: 100, y: 50)
            let bottom = TestImages.pixel(decoded, x: 100, y: 350)
            XCTAssertGreaterThan(top.r, 200); XCTAssertLessThan(top.b, 60)
            XCTAssertGreaterThan(bottom.b, 200); XCTAssertLessThan(bottom.r, 60)
        }
    }

    func testOrientationWithResizing() throws {
        let source = try rotatedSource()
        let half = try process(source) { $0.resize = .percentage(50) }
        XCTAssertEqual(half.pixelSize, PixelSize(width: 100, height: 200))
        let fitted = try process(source) { $0.resize = .exact(width: 100, height: 100, fit: .fit) }
        XCTAssertEqual(fitted.pixelSize, PixelSize(width: 50, height: 100))
        let info = try ImageInspector.inspect(fitted.outputURL)
        XCTAssertEqual(info.pixelSize, PixelSize(width: 50, height: 100))
    }

    func testExactFitAndCropOnDisk() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 2000, height: 1500), type: .jpeg, name: "l.jpg", in: directory)
        let fit = try process(source) { $0.resize = .exact(width: 1000, height: 1000, fit: .fit) }
        XCTAssertEqual(try ImageInspector.inspect(fit.outputURL).pixelSize, PixelSize(width: 1000, height: 750))
        let crop = try process(source) { $0.resize = .exact(width: 600, height: 600, fit: .crop) }
        XCTAssertEqual(try ImageInspector.inspect(crop.outputURL).pixelSize, PixelSize(width: 600, height: 600))
    }

    func testTransparencyBecomesWhiteInJPEGAndHEIC() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 400, height: 400, alpha: true), type: .png, name: "alpha.png", in: directory)
        XCTAssertTrue(source.info.hasAlpha)
        for format in OutputFormat.available where !format.keepsTransparency {
            let output = try process(source) { $0.format = format }
            XCTAssertTrue(output.notes.contains { $0.contains("Transparent areas") }, "\(format)")
            let decoded = try XCTUnwrap(TestImages.decodeDisplayed(output.outputURL))
            // The bottom-left quarter (CG origin) was cleared: top-left in image coordinates is (0, 399).
            let corner = TestImages.pixel(decoded, x: 10, y: 390)
            XCTAssertGreaterThan(corner.r, 240, "\(format)"); XCTAssertGreaterThan(corner.g, 240); XCTAssertGreaterThan(corner.b, 240)
            XCTAssertEqual(corner.a, 255)
        }
    }

    func testPNGKeepsTransparency() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 400, height: 400, alpha: true), type: .png, name: "alpha.png", in: directory)
        let output = try process(source) { $0.format = .png; $0.resize = .percentage(50) }
        XCTAssertTrue(try ImageInspector.inspect(output.outputURL).hasAlpha)
        let decoded = try XCTUnwrap(TestImages.decodeDisplayed(output.outputURL))
        XCTAssertEqual(TestImages.pixel(decoded, x: 5, y: 195).a, 0)
        XCTAssertFalse(output.notes.contains { $0.contains("Transparent areas") })
    }

    func testMetadataRemovalAndPreservation() throws {
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N",
                                    kCGImagePropertyGPSLongitude: 0.12, kCGImagePropertyGPSLongitudeRef: "W"]
        let exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05", kCGImagePropertyExifLensModel: "Test Lens"]
        let source = try TestImages.importImage(TestImages.noisy(width: 600, height: 400), type: .jpeg, name: "gps.jpg", in: directory,
                                                properties: [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyExifDictionary: exif])
        XCTAssertNotNil(TestImages.properties(of: source.url)[kCGImagePropertyGPSDictionary], "fixture has GPS")

        let stripped = try process(source) { $0.removeMetadata = true; $0.resize = .percentage(50) }
        let strippedProperties = TestImages.properties(of: stripped.outputURL)
        XCTAssertNil(strippedProperties[kCGImagePropertyGPSDictionary])
        let strippedExif = strippedProperties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(strippedExif[kCGImagePropertyExifDateTimeOriginal])
        XCTAssertNil(strippedExif[kCGImagePropertyExifLensModel])

        let kept = try process(source) { $0.removeMetadata = false; $0.resize = .percentage(50) }
        let keptProperties = TestImages.properties(of: kept.outputURL)
        let keptGPS = try XCTUnwrap(keptProperties[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        XCTAssertEqual((keptGPS[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue ?? 0, 51.5, accuracy: 0.001)
        let keptExif = keptProperties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertEqual(keptExif[kCGImagePropertyExifLensModel] as? String, "Test Lens")
        XCTAssertEqual((keptExif[kCGImagePropertyExifPixelXDimension] as? NSNumber)?.intValue ?? 300, 300, "dimensions describe the new file")
    }

    func testOriginalThatAlreadyFitsIsCopiedByteForByte() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 600, height: 400), type: .jpeg, name: "fits.jpg", in: directory)
        let output = try process(source) { $0.target = SizeTarget(bytes: 5_000_000); $0.removeMetadata = false }
        XCTAssertTrue(output.copiedOriginal)
        XCTAssertEqual(try Data(contentsOf: output.outputURL), try Data(contentsOf: source.url))
    }

    func testOriginalsAreNeverModified() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 1200, height: 900), type: .jpeg, name: "orig.jpg", in: directory)
        let before = try Data(contentsOf: source.url)
        let attributes = try FileManager.default.attributesOfItem(atPath: source.url.path)
        let modes: [(inout ProcessingSettings) -> Void] = [
            { $0.target = SizeTarget(bytes: 50_000) },
            { $0.resize = .exact(width: 300, height: 300, fit: .crop); $0.format = .png },
            { $0.removeMetadata = false; $0.target = SizeTarget(bytes: 5_000_000) },
            { $0.resize = .percentage(200); $0.preventUpscaling = false }
        ]
        for mode in modes {
            let output = try process(source, mode)
            XCTAssertNotEqual(output.outputURL, source.url)
        }
        XCTAssertEqual(try Data(contentsOf: source.url), before)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: source.url.path)[.modificationDate] as? Date,
                       attributes[.modificationDate] as? Date)
    }

    func testOutputNamesNeverCollide() throws {
        let source = try TestImages.importImage(TestImages.noisy(width: 100, height: 100), type: .png, name: "same.png", in: directory)
        let first = try process(source) { _ in }
        let second = try process(source) { _ in }
        XCTAssertNotEqual(first.outputURL, second.outputURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.outputURL.path))
    }
}

// MARK: - Memory

final class MemoryTests: XCTestCase {
    func testLargePhotoIsNotFullyDecodedWhenDownsizing() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // 48 MP: a full RGBA decode alone would need 192 MB.
        let url = directory.appendingPathComponent("huge.jpg")
        try autoreleasepool {
            _ = try TestImages.write(TestImages.noisy(width: 8000, height: 6000), type: .jpeg, to: url, quality: 0.85)
        }
        var settings = ProcessingSettings()
        settings.resize = .exact(width: 1600, height: 1600, fit: .fit)
        settings.target = SizeTarget(bytes: 500_000)
        var output: ProcessedImage?
        let measurement = try FootprintSampler.peakDuring {
            try autoreleasepool {
                output = try ImageProcessor.process(url, settings: settings, outputDirectory: directory, outputName: "small")
            }
        }
        let growth = Double(measurement.peak > measurement.baseline ? measurement.peak - measurement.baseline : 0) / 1_048_576
        print("MEMORY peak growth processing 48 MP → 1600 px: \(String(format: "%.1f", growth)) MB")
        XCTAssertEqual(output?.pixelSize, PixelSize(width: 1600, height: 1200))
        XCTAssertLessThanOrEqual(output?.byteCount ?? .max, 500_000)
        XCTAssertLessThan(growth, 150, "processing should not decode the full 192 MB bitmap")
    }
}

// MARK: - ZIP

final class ZipArchiveTests: XCTestCase {
    func testCRC32CheckValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        XCTAssertEqual(CRC32.checksum(Data()), 0)
    }

    func testArchiveStructureAndContents() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sub = directory.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let files = [
            (directory.appendingPathComponent("a.jpg"), Data((0..<5000).map { UInt8($0 % 251) })),
            (directory.appendingPathComponent("b.png"), Data("hello".utf8)),
            (sub.appendingPathComponent("a.jpg"), Data("duplicate name".utf8))
        ]
        for (url, data) in files { try data.write(to: url) }
        let zip = directory.appendingPathComponent("out.zip")
        try ZipArchive.create(at: zip, files: files.map(\.0))

        let archive = try Data(contentsOf: zip)
        func u16(_ offset: Int) -> Int { Int(archive[offset]) | Int(archive[offset + 1]) << 8 }
        func u32(_ offset: Int) -> UInt32 { (0..<4).reduce(UInt32(0)) { $0 | UInt32(archive[offset + $1]) << (8 * UInt32($1)) } }

        let end = archive.count - 22
        XCTAssertEqual(u32(end), 0x0605_4B50, "end of central directory")
        XCTAssertEqual(u16(end + 10), 3)
        var cursor = Int(u32(end + 16))
        var names: [String] = []
        for (_, data) in files {
            XCTAssertEqual(u32(cursor), 0x0201_4B50)
            let crc = u32(cursor + 16)
            let size = Int(u32(cursor + 20))
            let nameLength = u16(cursor + 28)
            let localOffset = Int(u32(cursor + 42))
            names.append(String(decoding: archive[(cursor + 46)..<(cursor + 46 + nameLength)], as: UTF8.self))
            XCTAssertEqual(crc, CRC32.checksum(data))
            XCTAssertEqual(size, data.count)
            XCTAssertEqual(u32(localOffset), 0x0403_4B50)
            let dataStart = localOffset + 30 + u16(localOffset + 26) + u16(localOffset + 28)
            XCTAssertEqual(archive[dataStart..<(dataStart + size)], data)
            cursor += 46 + nameLength
        }
        XCTAssertEqual(names, ["a.jpg", "b.png", "a-2.jpg"])
    }
}
