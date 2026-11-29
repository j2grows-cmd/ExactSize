import XCTest
import Foundation

/// Asserts that `body` completes within `seconds`. Used instead of `measure`
/// because XCTest on Linux fails measurements on noisy shared CI runners.
func assertCompletes(within seconds: TimeInterval, file: StaticString = #filePath, line: UInt = #line, _ body: () -> Void) {
    let start = Date()
    body()
    let elapsed = Date().timeIntervalSince(start)
    XCTAssertLessThan(elapsed, seconds, "took \(elapsed)s, budget \(seconds)s", file: file, line: line)
}
