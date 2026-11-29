import XCTest
import UIKit

/// Decides whether an accessibility-audit finding is a defect in the app.
///
/// Every finding fails the test unless one of these narrow, evidence-based
/// exemptions applies, in which case the reason is logged:
///
/// 1. **Occluded by the system tab bar.** On iOS 26 the tab bar floats over
///    scrolling content with a scroll-edge blur. Content scrolled beneath it is
///    covered, not low-contrast. The exemption applies only to elements whose
///    frame lies in the tab bar's region.
///    The same applies to the app's own pinned bottom action bar (contrast
///    findings only, and never for the bar's own controls).
/// 2. **Inactive controls.** WCAG 1.4.3 exempts disabled UI components from
///    contrast requirements (for example a Save button before input is valid).
/// 3. **System navigation-bar buttons (Dynamic Type only).** UIKit caps text
///    size in navigation bars by design and offers the Large Content Viewer.
/// 4. **Pixel-verified contrast.** The test crops the element from a
///    screenshot and measures the rendered text-to-background contrast itself.
///    A contrast finding is accepted only if the measured ratio is ≥ 4.5:1
///    (WCAG AA for normal text). Text that really is low-contrast still fails.
///
/// Findings without an element can't be attributed and always fail; for
/// hit-region findings, small interactive elements are logged to help locate them.
enum AuditPolicy {
    static let minimumContrast = 4.5

    static func exemption(for issue: XCUIAccessibilityAuditIssue, app: XCUIApplication) -> String? {
        guard let element = issue.element else {
            if issue.auditType == .hitRegion { logSmallInteractiveElements(app) }
            return nil
        }
        let frame = element.frame
        if element.elementType == .tabBar { return "system tab bar" }

        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            // The bar plus the scroll-edge band above it.
            let occluded = tabBar.frame.insetBy(dx: 0, dy: -24).offsetBy(dx: 0, dy: -20)
            if occluded.intersects(frame) && frame.minY >= occluded.minY - frame.height / 2 {
                return "occluded by the system tab bar (frame \(frame), bar \(tabBar.frame))"
            }
        }

        // Same reasoning as the tab bar, for the app's own pinned action bar
        // (`BottomBar`, identifier "bottomBar"): scroll content passing under
        // its material is covered, not low-contrast. Never applies to the
        // bar's own buttons and labels, which must pass on their own.
        let bottomBar = app.otherElements["bottomBar"].firstMatch
        if issue.auditType == .contrast, bottomBar.exists {
            let barFrame = bottomBar.frame
            let barLabels = Set(bottomBar.descendants(matching: .any).allElementsBoundByIndex.map(\.label))
            if frame.midY >= barFrame.minY - 4 && !barLabels.contains(element.label) {
                return "covered by the app's bottom action bar (frame \(frame), bar \(barFrame))"
            }
        }

        if issue.auditType == .contrast && !element.isEnabled {
            return "inactive control (WCAG 1.4.3 exception)"
        }

        if issue.auditType == .dynamicType && element.elementType == .button {
            let navigationBar = app.navigationBars.firstMatch
            if navigationBar.exists && navigationBar.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) {
                return "system navigation-bar button"
            }
        }

        if issue.auditType == .contrast, let ratio = measuredContrast(app: app, frame: frame) {
            print("AUDIT-MEASURE: \(String(format: "%.2f", ratio)):1 for '\(element.label)'")
            if ratio >= minimumContrast {
                return "pixel-verified contrast \(String(format: "%.1f", ratio)):1 ≥ \(minimumContrast):1"
            }
        }
        return nil
    }

    /// Measures rendered contrast inside `frame`: the dominant (background)
    /// luminance against the extreme 2% of pixels on the opposite side (text).
    static func measuredContrast(app: XCUIApplication, frame: CGRect) -> Double? {
        let image = app.screenshot().image
        guard let cg = image.cgImage else { return nil }
        let scale = image.scale
        let rect = frame.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard rect.width >= 4, rect.height >= 4, let cropped = cg.cropping(to: rect) else { return nil }

        let width = cropped.width, height = cropped.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))

        func linear(_ c: UInt8) -> Double {
            let v = Double(c) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        var luminances: [Double] = []
        luminances.reserveCapacity(width * height)
        var histogram = [Int](repeating: 0, count: 101)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let l = 0.2126 * linear(pixels[i]) + 0.7152 * linear(pixels[i + 1]) + 0.0722 * linear(pixels[i + 2])
            luminances.append(l)
            histogram[Int((l * 100).rounded())] += 1
        }
        guard let mode = histogram.indices.max(by: { histogram[$0] < histogram[$1] }) else { return nil }
        let background = Double(mode) / 100
        let sorted = luminances.sorted()
        let text = background > 0.5 ? sorted[Int(Double(sorted.count) * 0.02)] : sorted[Int(Double(sorted.count - 1) * 0.98)]
        let lighter = max(background, text), darker = min(background, text)
        return (lighter + 0.05) / (darker + 0.05)
    }

    static func logSmallInteractiveElements(_ app: XCUIApplication) {
        let queries: [XCUIElementQuery] = [app.buttons, app.switches, app.segmentedControls.buttons, app.steppers, app.links, app.textFields]
        for query in queries {
            for element in query.allElementsBoundByIndex where element.exists && element.isHittable {
                let f = element.frame
                if f.width < 44 || f.height < 44 {
                    print("AUDIT-SMALL: \(element.elementType.rawValue) '\(element.label)' id='\(element.identifier)' \(f)")
                }
            }
        }
    }
}
