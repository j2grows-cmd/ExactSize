import XCTest
import UIKit

/// Runs Apple's automated accessibility audit (all audit types) across every
/// primary screen in light mode, dark mode and an accessibility text size.
///
/// Every finding is logged with the element description. For contrast findings
/// a crop of the flagged region is also printed as base64 PNG (`AUDITIMG`
/// lines) so the exact pixels can be inspected from CI logs.
///
/// Only issues covered by an evidence-based `AuditPolicy` exemption are
/// ignored; every other finding in the app's own UI fails the test.
final class AccessibilityAuditTests: XCTestCase {
    enum Appearance: String { case light, dark }
    private var pinnedSize = false
    private var loggedScreens: Set<String> = []

    override func setUp() {
        continueAfterFailure = true
    }

    /// `contentSize` pins the text size. Default-size audits leave it unpinned
    /// so the Dynamic Type audit can vary the size itself (pinning it made every
    /// label report "Dynamic Type partially unsupported").
    private func launch(appearance: Appearance = .light, contentSize: String? = nil, seed: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-J2UITesting", "-J2SkipOnboarding", "-J2Appearance", appearance.rawValue]
        if seed { arguments.append("-J2SeedDemoData") }
        if let contentSize { arguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
        pinnedSize = contentSize != nil
        app.launchArguments = arguments
        app.launch()
        let marker = seed ? app.buttons["configure.process"] : app.buttons["import.photos"]
        XCTAssertTrue(marker.waitForExistence(timeout: 20), "first screen did not appear")
        return app
    }

    private func audit(_ app: XCUIApplication, screen: String, file: StaticString = #filePath, line: UInt = #line) throws {
        // Let entrance animations settle so contrast is sampled on the final frame.
        Thread.sleep(forTimeInterval: 1.0)
        // When the text size is pinned by a launch argument the audit can't vary
        // it, so the Dynamic Type check is meaningless there; every other check runs.
        let types: XCUIAccessibilityAuditType = pinnedSize ? XCUIAccessibilityAuditType.all.subtracting(.dynamicType) : .all
        try app.performAccessibilityAudit(for: types) { issue in
            let element = issue.element
            let description = element?.debugDescription.replacingOccurrences(of: "\n", with: " ").prefix(400) ?? "no element"
            if let reason = AuditPolicy.exemption(for: issue, app: app) {
                print("AUDIT-EXEMPT[\(screen)]: \(issue.compactDescription) — \(reason)")
                return true
            }
            print("AUDIT[\(screen)]: \(issue.auditType) \(issue.compactDescription) — \(description) — \(issue.detailedDescription.replacingOccurrences(of: "\n", with: " ").prefix(300))")
            if element == nil && issue.auditType == .contrast && !self.loggedScreens.contains(screen) {
                // Unattributed findings can't be cropped, so log the whole screen once for inspection.
                self.loggedScreens.insert(screen)
                self.logCrop(app, frame: app.frame, tag: "\(screen)-fullscreen")
            }
            if issue.auditType == .contrast, let frame = element?.frame {
                self.logCrop(app, frame: frame, tag: "\(screen)-\(Int(frame.minX))-\(Int(frame.minY))")
            }
            return false
        }
    }

    private func logCrop(_ app: XCUIApplication, frame: CGRect, tag: String) {
        let image = app.screenshot().image
        let scale = image.scale
        guard let cg = image.cgImage else { return }
        let bounds = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        let rect = frame.insetBy(dx: -12, dy: -8)
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .integral
            .intersection(bounds)
        guard !rect.isEmpty, let cropped = cg.cropping(to: rect), let png = UIImage(cgImage: cropped).pngData() else { return }
        let encoded = png.base64EncodedString()
        var index = 0
        var start = encoded.startIndex
        while start < encoded.endIndex {
            let end = encoded.index(start, offsetBy: 3000, limitedBy: encoded.endIndex) ?? encoded.endIndex
            print("AUDITIMG \(tag) \(index) \(encoded[start..<end])")
            index += 1
            start = end
        }
    }

    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    // MARK: Screens
    //
    // Add a navigation helper and one test per appearance for every new screen.

    private func openResults(_ app: XCUIApplication) {
        app.buttons["configure.process"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["results.summary"].waitForExistence(timeout: 90))
    }

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["import.settings"].tap()
        XCTAssertTrue(app.buttons["settings.privacyPolicy"].waitForExistence(timeout: 5))
    }

    private let largeText = "UICTContentSizeCategoryAccessibilityXL"

    func testImportLight() throws { try audit(launch(seed: false), screen: "import-light") }
    func testImportDark() throws { try audit(launch(appearance: .dark, seed: false), screen: "import-dark") }
    func testImportLargeText() throws { try audit(launch(contentSize: largeText, seed: false), screen: "import-axxl") }

    func testConfigureLight() throws { try audit(launch(), screen: "configure-light") }
    func testConfigureDark() throws { try audit(launch(appearance: .dark), screen: "configure-dark") }
    func testConfigureLargeText() throws { try audit(launch(contentSize: largeText), screen: "configure-axxl") }

    func testResultsLight() throws { let app = launch(); openResults(app); try audit(app, screen: "results-light") }
    func testResultsDark() throws { let app = launch(appearance: .dark); openResults(app); try audit(app, screen: "results-dark") }
    func testResultsLargeText() throws { let app = launch(contentSize: largeText); openResults(app); try audit(app, screen: "results-axxl") }

    func testSettingsLight() throws { let app = launch(seed: false); openSettings(app); try audit(app, screen: "settings-light") }
    func testSettingsDark() throws { let app = launch(appearance: .dark, seed: false); openSettings(app); try audit(app, screen: "settings-dark") }
    func testHowItWorksLight() throws {
        let app = launch(seed: false); openSettings(app)
        app.buttons["settings.howItWorks"].tap()
        XCTAssertTrue(app.navigationBars["How it works"].waitForExistence(timeout: 5))
        try audit(app, screen: "howitworks-light")
    }

    func testSettingsLargeText() throws { let app = launch(contentSize: largeText, seed: false); openSettings(app); try audit(app, screen: "settings-axxl") }

    private func launchOnboarding(appearance: Appearance) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-J2UITesting", "-J2Appearance", appearance.rawValue]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 15), "Onboarding did not appear")
        pinnedSize = false
        return app
    }

    func testOnboardingLight() throws { try audit(launchOnboarding(appearance: .light), screen: "onboarding-light") }
    func testOnboardingDark() throws { try audit(launchOnboarding(appearance: .dark), screen: "onboarding-dark") }
}
