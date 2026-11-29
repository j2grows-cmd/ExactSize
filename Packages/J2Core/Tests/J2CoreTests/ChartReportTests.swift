import XCTest
@testable import J2Core

final class ChartSeriesTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func p(_ day: Int, _ v: Double?) -> ChartPoint { ChartPoint(date: t0.addingTimeInterval(Double(day) * 86_400), value: v) }

    func testSegmentsBreakAtGaps() {
        let segments = ChartSeries.segments([p(2, 3), p(0, 1), p(1, nil), p(3, 4)])
        XCTAssertEqual(segments.map { $0.map(\.value) }, [[1], [3, 4]])
        XCTAssertTrue(ChartSeries.segments([]).isEmpty)
    }

    func testDownsampleKeepsEndpointsAndBound() {
        let points = (0..<10_000).map { p($0, Double($0 % 7)) }
        let reduced = ChartSeries.downsample(points, maxPoints: 100)
        XCTAssertLessThanOrEqual(reduced.count, 100)
        XCTAssertEqual(reduced.first, points.first)
        XCTAssertEqual(reduced.last, points.last)
        XCTAssertEqual(reduced.map(\.date), reduced.map(\.date).sorted())
        XCTAssertEqual(ChartSeries.downsample(Array(points.prefix(5)), maxPoints: 100).count, 5)
        XCTAssertEqual(ChartSeries.downsample([p(0, nil), p(1, 2)], maxPoints: 10).count, 1, "gaps are dropped")
    }

    func testDailyCountsFillEmptyDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let end = t0
        let dates = [end, end.addingTimeInterval(-60), end.addingTimeInterval(-2 * 86_400), end.addingTimeInterval(-30 * 86_400)]
        let counts = ChartSeries.dailyCounts(dates, days: 7, endingOn: end, calendar: calendar)
        XCTAssertEqual(counts.count, 7)
        XCTAssertEqual(counts.last?.value, 2)
        XCTAssertEqual(counts[4].value, 1)
        XCTAssertEqual(counts.compactMap(\.value).reduce(0, +), 3, "out-of-window dates are excluded")
        XCTAssertTrue(ChartSeries.dailyCounts(dates, days: 0, endingOn: end).isEmpty)
    }

    func testYDomainIncludesBandAndNeverCollapses() {
        let domain = ChartSeries.yDomain([p(0, 5), p(1, 6)], including: 2...10)
        XCTAssertLessThan(domain.lowerBound, 2)
        XCTAssertGreaterThan(domain.upperBound, 10)
        let flat = ChartSeries.yDomain([p(0, 0), p(1, 0)])
        XCTAssertGreaterThan(flat.upperBound - flat.lowerBound, 0)
        XCTAssertEqual(ChartSeries.yDomain([]), 0...1)
    }

    func testNiceTicks() {
        XCTAssertEqual(ChartSeries.ticks(for: 0...10, count: 5), [0, 2, 4, 6, 8, 10])
        XCTAssertEqual(ChartSeries.ticks(for: 0.13...0.92, count: 4), [0.2, 0.4, 0.6, 0.8])
        XCTAssertEqual(ChartSeries.ticks(for: -5...5, count: 2), [-5, 0, 5])
        XCTAssertEqual(ChartSeries.ticks(for: 3...3), [3])
    }
}

final class ReportTests: XCTestCase {
    typealias F = ReportLayout.Fragment

    func testFragmentsFillPagesInOrder() {
        let pages = ReportLayout.paginate([F(height: 40), F(height: 40), F(height: 40)], pageHeight: 100)
        XCTAssertEqual(pages, [[0, 1], [2]])
    }

    func testHeadingMovesWithItsContent() {
        // A heading at the bottom of a page must not be orphaned.
        let pages = ReportLayout.paginate([F(height: 80), F(height: 10, keepWithNext: true), F(height: 30)], pageHeight: 100)
        XCTAssertEqual(pages, [[0], [1, 2]])
    }

    func testOversizedFragmentsGetTheirOwnPages() {
        let pages = ReportLayout.paginate([F(height: 10), F(height: 250), F(height: 10)], pageHeight: 100)
        XCTAssertEqual(pages, [[0], [1], [2]])
    }

    func testOversizedKeepRunIsSplitRatherThanLooping() {
        let fragments = [F(height: 60, keepWithNext: true), F(height: 60, keepWithNext: true), F(height: 60)]
        let pages = ReportLayout.paginate(fragments, pageHeight: 100)
        XCTAssertEqual(pages.flatMap { $0 }, [0, 1, 2])
        XCTAssertEqual(pages.count, 3)
    }

    func testEveryFragmentPlacedExactlyOnce() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let fragments = (0..<Int.random(in: 0...40, using: &generator)).map { _ in
                F(height: Double.random(in: 1...150, using: &generator), keepWithNext: Bool.random(using: &generator))
            }
            let pages = ReportLayout.paginate(fragments, pageHeight: 100)
            XCTAssertEqual(pages.flatMap { $0 }, Array(fragments.indices))
            XCTAssertFalse(pages.contains { $0.isEmpty })
        }
    }

    func testTableColumnWidths() {
        let table = ReportTable(headers: ["A", "B"], rows: [["1", "2"]], columnWeights: [3, 1])
        XCTAssertEqual(table.columnWidths(totalWidth: 400), [300, 100])
        XCTAssertEqual(ReportTable(headers: ["A", "B"], rows: []).columnWidths(totalWidth: 100), [50, 50])
        XCTAssertEqual(ReportTable(headers: [], rows: []).columnWidths(totalWidth: 100), [])
    }

    func testChartIsDownsampledForPrinting() {
        let points = (0..<1_000).map { ChartPoint(date: Date(timeIntervalSince1970: Double($0) * 3600), value: Double($0)) }
        XCTAssertLessThanOrEqual(ReportChart(title: "t", points: points, maxPoints: 50).plottedPoints.count, 50)
    }
}
