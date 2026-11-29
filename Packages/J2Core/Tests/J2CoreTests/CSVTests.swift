import XCTest
@testable import J2Core

final class CSVTests: XCTestCase {
    func testEscaping() {
        XCTAssertEqual(CSVWriter.escape("plain"), "plain")
        XCTAssertEqual(CSVWriter.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSVWriter.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVWriter.escape("line\nbreak"), "\"line\nbreak\"")
    }

    func testFormulaInjectionIsNeutralised() {
        XCTAssertEqual(CSVWriter.escape("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"")
        XCTAssertEqual(CSVWriter.escape("+1"), "'+1")
        XCTAssertEqual(CSVWriter.escape("@cmd"), "'@cmd")
        // Numeric cells are not text and stay numeric.
        XCTAssertEqual(CSVWriter.render(.number(-1.5, places: 1)), "-1.5")
    }

    func testMissingValuesAreEmptyNotZero() {
        var writer = CSVWriter(header: ["Date", "pH", "Nitrate"])
        writer.append([.date(Date(timeIntervalSince1970: 0)), .number(7.2, places: 2), .empty])
        writer.append([.text("short row")])
        let rows = CSVParser.parse(writer.render())
        XCTAssertEqual(rows[0], ["Date", "pH", "Nitrate"])
        XCTAssertEqual(rows[1], ["1970-01-01T00:00:00Z", "7.20", ""])
        XCTAssertEqual(rows[2], ["short row", "", ""])
    }

    func testRoundTripThroughParser() {
        var writer = CSVWriter(header: ["Notes"])
        let tricky = ["comma, here", "quote \" here", "multi\nline", "émoji 🐠", "=SUM(A1)"]
        tricky.forEach { writer.append([.text($0)]) }
        let parsed = CSVParser.parse(String(decoding: writer.data(), as: UTF8.self)).dropFirst().map { $0[0] }
        XCTAssertEqual(parsed, ["comma, here", "quote \" here", "multi\nline", "émoji 🐠", "'=SUM(A1)"])
    }

    func testDataHasBOMAndCRLF() {
        let writer = CSVWriter(header: ["A"])
        let data = writer.data()
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertTrue(writer.render().hasSuffix("\r\n"))
    }
}

