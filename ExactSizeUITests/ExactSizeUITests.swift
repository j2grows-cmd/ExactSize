import XCTest

final class ExactSizeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `seed` adds three generated sample photos (DEBUG builds only), because
    /// the system Photos picker runs out of process and can't be scripted.
    private func launch(seed: Bool = true, skipOnboarding: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-J2UITesting"]
        if skipOnboarding { arguments.append("-J2SkipOnboarding") }
        if seed { arguments.append("-J2SeedDemoData") }
        app.launchArguments = arguments
        app.launch()
        if skipOnboarding {
            let marker = seed ? app.buttons["configure.process"] : app.buttons["import.photos"]
            XCTAssertTrue(marker.waitForExistence(timeout: 20), "first screen did not appear")
        }
        return app
    }

    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp() }
    }

    func testOnboardingCanBeSkipped() {
        let app = launch(seed: false, skipOnboarding: false)
        let skip = app.buttons["onboarding.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 15))
        skip.tap()
        XCTAssertTrue(app.buttons["import.photos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["import.files"].exists)
    }

    func testImportScreenOffersPhotosAndFiles() {
        let app = launch(seed: false)
        XCTAssertTrue(app.buttons["import.photos"].isHittable)
        XCTAssertTrue(app.buttons["import.files"].exists)
    }

    func testConfigureShowsOriginalDetails() {
        let app = launch()
        let info = app.descendants(matching: .any)["configure.originalInfo"]
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        // VoiceOver labels use localised number formatting ("2,268" in English).
        let digits = info.label.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " ", with: " ")
        XCTAssertTrue(digits.contains("2268 by 3024"), info.label)
        XCTAssertTrue(info.label.contains("JPEG"), info.label)
    }

    func testFitToTargetAndSeeResults() {
        let app = launch()
        let preset = app.buttons["target.100000"]
        scrollTo(preset, in: app)
        preset.tap()
        XCTAssertTrue(app.buttons["configure.process"].label.contains("100 KB"), app.buttons["configure.process"].label)
        app.buttons["configure.process"].tap()
        let summary = app.descendants(matching: .any)["results.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 90), "results did not appear")
        XCTAssertTrue(summary.label.contains("All 3 photos are ready"), summary.label)
        XCTAssertTrue(app.descendants(matching: .any)["results.saved"].exists)
        XCTAssertTrue(app.buttons["export.zip"].exists, "ZIP offered for several photos")
        XCTAssertTrue(app.buttons["export.share"].isEnabled)
        // Before/after comparison.
        app.buttons["Before"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["results.preview"].waitForExistence(timeout: 2))
    }

    func testExactDimensionPreset() {
        let app = launch()
        let exact = app.buttons["Exact"]
        scrollTo(exact, in: app)
        exact.tap()
        let presets = app.buttons["dimensions.presets"]
        scrollTo(presets, in: app)
        presets.tap()
        app.buttons["Passport / ID (600 × 600)"].tap()
        let output = element(app, containing: "This photo becomes")
        scrollTo(output, in: app)
        XCTAssertTrue(output.label.contains("600 × 600") || element(app, containing: "600 × 600").exists, output.label)
    }

    func testCancelOrFinishBothLeadToResults() {
        let app = launch()
        let preset = app.buttons["target.50000"]
        scrollTo(preset, in: app)
        preset.tap()
        app.buttons["configure.process"].tap()
        let cancel = app.buttons["processing.cancel"]
        if cancel.waitForExistence(timeout: 3) && cancel.isHittable { cancel.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["results.summary"].waitForExistence(timeout: 90))
    }

    func testStartOverReturnsToImport() {
        let app = launch()
        app.buttons["configure.process"].tap()
        XCTAssertTrue(app.buttons["results.startOver"].waitForExistence(timeout: 90))
        app.buttons["results.startOver"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Start over", "results.startOver")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["import.photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["import.continue"].exists, "photos cleared")
    }

    func testSettingsShowsPrivacyPolicy() {
        let app = launch(seed: false)
        app.buttons["import.settings"].tap()
        let privacy = app.buttons["settings.privacyPolicy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        for _ in 0..<6 where !privacy.isHittable { app.swipeUp() }
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy policy"].waitForExistence(timeout: 5))
    }

    /// Screenshot capture for App Store preparation (see docs/SCREENSHOTS.md).
    /// Attachments are kept in the result bundle.
    func testCaptureScreenshots() {
        let app = launch()
        attach(app, "02-configure")
        let preset = app.buttons["target.200000"]
        scrollTo(preset, in: app)
        preset.tap()
        app.buttons["configure.process"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["results.summary"].waitForExistence(timeout: 90))
        attach(app, "03-results")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
