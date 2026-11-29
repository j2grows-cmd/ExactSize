import XCTest
@testable import J2Core

final class NumberInputTests: XCTestCase {
    func testEmptyIsMissingNotZero() throws {
        XCTAssertNil(try NumberInput.parse(""))
        XCTAssertNil(try NumberInput.parse("  \n"))
        XCTAssertEqual(try NumberInput.parse("0"), 0)
    }

    func testDecimalSeparatorsAndSigns() throws {
        XCTAssertEqual(try NumberInput.parse("7.4"), 7.4)
        XCTAssertEqual(try NumberInput.parse("7,4"), 7.4)
        XCTAssertEqual(try NumberInput.parse(".5"), 0.5)
        XCTAssertEqual(try NumberInput.parse("\u{2212}2"), -2)
        XCTAssertEqual(try NumberInput.parse("+3"), 3)
    }

    func testRejectsInvalidText() {
        for text in ["abc", "1.2.3", "1,000.5", "7.4kg", "--1", "1-", "1e5", "NaN", "inf"] {
            XCTAssertThrowsError(try NumberInput.parse(text), text)
        }
    }

    func testRangeValidation() {
        XCTAssertThrowsError(try NumberInput.parse("15", within: 0...14))
        XCTAssertEqual(try NumberInput.parse("14", within: 0...14), 14)
        XCTAssertNil(try NumberInput.parse("", within: 0...14))
    }

    func testFormatting() {
        XCTAssertEqual(NumberFormatting.plain(7.456, places: 2), "7.46")
        XCTAssertEqual(NumberFormatting.display(7.25, places: 2, locale: Locale(identifier: "de_DE")), "7,25")
        XCTAssertEqual(Precision.round(-0.25, places: 1), -0.3, accuracy: 1e-9)
    }
}

final class TextSearchTests: XCTestCase {
    func testTokensAreCaseAndDiacriticInsensitive() {
        XCTAssertTrue(TextSearch.matches("cafe", fields: ["Café visit"]))
        XCTAssertTrue(TextSearch.matches("VISIT café", fields: ["Café visit"]))
        XCTAssertFalse(TextSearch.matches("tea", fields: ["Café visit"]))
        XCTAssertTrue(TextSearch.matches("", fields: ["anything"]))
    }

    func testTagPrefixSearch() {
        XCTAssertTrue(TextSearch.matches("#plan", fields: ["x"], tags: ["Plants"]))
        XCTAssertFalse(TextSearch.matches("#plan", fields: ["Plants"], tags: []), "# matches tags only")
    }

    func testTagParsingAndGrouping() {
        XCTAssertEqual(TextSearch.parseTags("plants, #shrimp,  Plants , ,breeding"), ["plants", "shrimp", "breeding"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let dates = [Date(timeIntervalSince1970: 3000), Date(timeIntervalSince1970: 1000), Date(timeIntervalSince1970: 200_000)]
        let groups = TextSearch.groupByDay(dates, date: { $0 }, calendar: calendar)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[1].items, [Date(timeIntervalSince1970: 3000), Date(timeIntervalSince1970: 1000)])
    }
}
