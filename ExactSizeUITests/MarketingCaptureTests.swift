import UIKit
import XCTest

/// Captures the six App Store screens from the real app. Not a functional
/// test: it only runs when `J2_MARKETING_OUTPUT` is set (pass it to xcodebuild
/// as `TEST_RUNNER_J2_MARKETING_OUTPUT=<dir>`), which
/// `scripts/marketing/generate-app-store-assets.sh` does. Each capture writes
/// `<device>-<nn>.png` (full screen at native resolution) and `<device>-<nn>.json`
/// (the frames of the elements the marketing layout magnifies, in pixels, plus
/// any values the artwork quotes, such as the before and after file sizes).
final class MarketingCaptureTests: XCTestCase {
    private struct CaptureError: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    private var outputDirectory: URL!
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment["J2_MARKETING_OUTPUT"], !path.isEmpty else {
            throw XCTSkip("Marketing capture runs only from scripts/marketing/generate-app-store-assets.sh")
        }
        outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Shots

    /// 1 – Perfect Size. Every Time. A real 4.8 MB photo fitted to 200 KB.
    func test01PerfectSize() throws {
        let app = launch(seed: "hero")
        selectTarget("target.200000", in: app)
        app.buttons["configure.process"].tap()
        let summary = app.descendants(matching: .any)["results.summary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 180), "results did not appear")
        let sizes = try fileSizes(in: summary.label)
        XCTAssertEqual(sizes.before, "4.8 MB", "the hero photo must show as 4.8 MB: \(summary.label)")
        settle()
        try capture(1, app: app, callout: elements(app, "results.summary"),
                    values: ["before": sizes.before, "after": sizes.after, "summary": summary.label])
    }

    /// 2 – Compress to Your Target Size. Configure with 200 KB selected.
    func test02TargetSize() throws {
        let app = launch(seed: "hero")
        selectTarget("target.200000", in: app)
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'target.'")).allElementsBoundByIndex
        let header = app.staticTexts["Maximum file size"].firstMatch
        let footer = element(app, containing: "or smaller, measured")
        position(footer, atFraction: 0.86, in: app)
        settle()
        try capture(2, app: app, callout: [header, footer] + chips)
    }

    /// 3 – Resize with Precision. Exact 600 × 600 (passport / ID preset).
    func test03ExactDimensions() throws {
        let app = launch(seed: "hero")
        selectTarget("target.200000", in: app)
        position(app.descendants(matching: .any)["dimensions.mode"].firstMatch, atFraction: 0.4, in: app)
        app.buttons["Exact"].tap()
        let presets = app.buttons["dimensions.presets"]
        position(presets, atFraction: 0.6, in: app)
        presets.tap()
        let passport = app.buttons["Passport / ID (600 × 600)"]
        XCTAssertTrue(passport.waitForExistence(timeout: 5))
        passport.tap()
        let output = app.descendants(matching: .any)["dimensions.outputSize"].firstMatch
        XCTAssertTrue(output.waitForExistence(timeout: 5))
        XCTAssertTrue(output.label.contains("600 × 600") || element(app, containing: "600 × 600").exists, output.label)
        position(output, atFraction: 0.8, in: app)
        settle()
        try capture(3, app: app, callout: elements(app, "dimensions.width") + elements(app, "dimensions.height")
                    + elements(app, "dimensions.outputSize"))
    }

    /// 4 – Convert Image Formats. The JPEG / PNG / HEIC picker.
    func test04Formats() throws {
        let app = launch(seed: "hero")
        // The picker's identifier is shared by its segments, so frames come from the segments themselves.
        selectTarget("target.200000", in: app)
        let picker = app.descendants(matching: .any)["format.picker"].firstMatch
        position(picker, atFraction: 0.5, in: app)
        let segments = ["JPEG", "PNG", "HEIC"].map { app.buttons[$0].firstMatch }.filter(\.exists)
        XCTAssertGreaterThanOrEqual(segments.count, 2, "format segments missing")
        segments.last?.tap()
        position(picker, atFraction: 0.5, in: app)
        settle()
        try capture(4, app: app, callout: [app.staticTexts["Format"].firstMatch] + segments,
                    values: ["formats": segments.map(\.label).joined(separator: ",")])
    }

    /// 5 – Your Photos Stay Private. The import screen and its privacy note.
    func test05Private() throws {
        let app = launch(seed: nil)
        let note = app.descendants(matching: .any)["import.privacyNote"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        settle()
        try capture(5, app: app, callout: elements(app, "import.privacyNote"))
    }

    /// 6 – Pay Once. Yours Forever. Batch results for six photos.
    func test06Batch() throws {
        let app = launch(seed: "batch", expectedPhotos: 6)
        selectTarget("target.500000", in: app)
        app.buttons["configure.process"].tap()
        let summary = app.descendants(matching: .any)["results.summary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 300), "results did not appear")
        let summaryLabel = summary.label
        XCTAssertTrue(summaryLabel.contains("All 6 photos are ready"), summaryLabel)
        let list = app.descendants(matching: .any)["results.list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let rows = elements(app, "results.list")
        position(rows.last ?? list, atFraction: 0.9, in: app, alignBottom: true)
        settle()
        try capture(6, app: app, callout: elements(app, "results.list"), values: ["summary": summaryLabel])
    }

    // MARK: Helpers

    private func launch(seed: String?, expectedPhotos: Int = 1) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-J2UITesting", "-J2SkipOnboarding", "-J2Appearance", "light",
                         "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        if let seed { arguments += ["-J2SeedMarketing", seed] }
        app.launchArguments = arguments
        app.launch()
        if seed != nil {
            // Generating 12-megapixel photos with tuned file sizes takes a while in a Debug build.
            let process = app.buttons["configure.process"]
            XCTAssertTrue(process.waitForExistence(timeout: 240), "Configure did not appear")
            let label = expectedPhotos == 1 ? "photo" : "\(expectedPhotos) photos"
            let ready = NSPredicate(format: "label CONTAINS %@", label)
            expectation(for: ready, evaluatedWith: process)
            waitForExpectations(timeout: 60)
        } else {
            XCTAssertTrue(app.buttons["import.photos"].waitForExistence(timeout: 20), "Import did not appear")
        }
        return app
    }

    /// Every element carrying `identifier`. SwiftUI copies a container's
    /// identifier onto its children, so a card can be several elements.
    private func elements(_ app: XCUIApplication, _ identifier: String) -> [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: identifier).allElementsBoundByIndex
    }

    private func selectTarget(_ identifier: String, in app: XCUIApplication) {
        let chip = app.buttons[identifier].firstMatch
        position(chip, atFraction: 0.6, in: app)
        chip.tap()
    }

    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Scrolls the vertical scroll view holding `element` with slow drags (no
    /// momentum) until the element's centre sits at `fraction` of the screen height.
    private func position(_ element: XCUIElement, atFraction fraction: CGFloat, in app: XCUIApplication, alignBottom: Bool = false) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "missing \(element)")
        let window = app.windows.firstMatch.frame
        let identifier = element.identifier
        let scrollView = identifier.isEmpty
            ? app.scrollViews.firstMatch
            : app.scrollViews.containing(.any, identifier: identifier).firstMatch
        let area = scrollView.exists ? scrollView.frame : window
        for _ in 0..<14 {
            let delta = (alignBottom ? element.frame.maxY : element.frame.midY) - window.height * fraction
            if abs(delta) < 20 { break }
            let step = max(-area.height * 0.4, min(area.height * 0.4, delta))
            let origin = app.coordinate(withNormalizedOffset: .zero)
            // The 16 pt margin beside the cards holds no controls, so a drag can't tap anything.
            let x = area.minX + 6
            let start = origin.withOffset(CGVector(dx: x, dy: area.midY + step / 2))
            let end = origin.withOffset(CGVector(dx: x, dy: area.midY - step / 2))
            let before = element.frame.minY
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            if abs(element.frame.minY - before) < 2 { break } // reached the end of the content
        }
    }

    /// Lets thumbnails decode and animations finish.
    private func settle() {
        Thread.sleep(forTimeInterval: 2.5)
    }

    private func fileSizes(in label: String) throws -> (before: String, after: String) {
        let pattern = try NSRegularExpression(pattern: #"([0-9.]+ (?:bytes|KB|MB)) → ([0-9.]+ (?:bytes|KB|MB))"#)
        let range = NSRange(label.startIndex..., in: label)
        guard let match = pattern.firstMatch(in: label, range: range),
              let before = Range(match.range(at: 1), in: label), let after = Range(match.range(at: 2), in: label) else {
            throw CaptureError(message: "No file sizes in the results summary: \(label)")
        }
        return (String(label[before]), String(label[after]))
    }

    private func capture(_ number: Int, app: XCUIApplication, callout: [XCUIElement], values: [String: String] = [:]) throws {
        let screenshot = XCUIScreen.main.screenshot()
        let name = String(format: "%@-%02d", device, number)
        let image = screenshot.image
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let window = app.windows.firstMatch.frame
        let scale = pixelWidth / window.width
        let frames = callout.filter { $0.exists && !$0.frame.isEmpty }.map(\.frame)
        var metadata: [String: Any] = [
            "shot": number,
            "device": device,
            "pixelSize": [pixelWidth, pixelHeight],
            "pointSize": [window.width, window.height],
            "scale": scale,
            "values": values
        ]
        if let first = frames.first {
            let union = frames.dropFirst().reduce(first) { $0.union($1) }
                .insetBy(dx: -16, dy: -22)
                .intersection(window)
            metadata["callout"] = [union.minX * scale, union.minY * scale, union.width * scale, union.height * scale]
        }
        let json = try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted, .sortedKeys])
        do {
            try screenshot.pngRepresentation.write(to: outputDirectory.appendingPathComponent(name + ".png"))
            try json.write(to: outputDirectory.appendingPathComponent(name + ".json"))
        } catch {
            print("MARKETING: couldn't write \(name) to \(outputDirectory.path): \(error)")
        }

        // Copies in the result bundle, recovered by the script if the folder above isn't writable.
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let metadataAttachment = XCTAttachment(data: json, uniformTypeIdentifier: "public.json")
        metadataAttachment.name = name + ".json"
        metadataAttachment.lifetime = .keepAlways
        add(metadataAttachment)
    }
}
