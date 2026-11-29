import Foundation

/// A platform-neutral description of a printable report. The app renders it
/// to PDF (`PDFReportRenderer`, UIKit); tests and other platforms can inspect
/// or render it differently.
public struct ReportDocument: Equatable, Sendable {
    public var title: String
    public var subtitle: String?
    /// Printed in every page footer, e.g. "MyApp · Generated 1 Jan 2027".
    public var footer: String
    public var blocks: [ReportBlock]

    public init(title: String, subtitle: String? = nil, footer: String, blocks: [ReportBlock]) {
        self.title = title
        self.subtitle = subtitle
        self.footer = footer
        self.blocks = blocks
    }
}

public enum ReportBlock: Equatable, Sendable {
    case heading(String)
    case paragraph(String)
    case bullets([String])
    /// Label/value rows, e.g. "Created: 3 Jan".
    case keyValues([KeyValue])
    case table(ReportTable)
    case chart(ReportChart)
    /// Small italic text, e.g. a disclaimer.
    case note(String)
    case spacer(Double)

    public struct KeyValue: Equatable, Sendable {
        public var key: String
        public var value: String
        public init(_ key: String, _ value: String) {
            self.key = key
            self.value = value
        }
    }
}

public struct ReportTable: Equatable, Sendable {
    public var headers: [String]
    public var rows: [[String]]
    /// Relative column widths; equal widths when empty.
    public var columnWeights: [Double]

    public init(headers: [String], rows: [[String]], columnWeights: [Double] = []) {
        self.headers = headers
        self.rows = rows
        self.columnWeights = columnWeights
    }

    /// Column widths summing to `totalWidth`.
    public func columnWidths(totalWidth: Double) -> [Double] {
        let count = max(headers.count, rows.map(\.count).max() ?? 0)
        guard count > 0 else { return [] }
        let weights = columnWeights.count == count && columnWeights.allSatisfy({ $0 > 0 }) ? columnWeights : Array(repeating: 1, count: count)
        let total = weights.reduce(0, +)
        return weights.map { totalWidth * $0 / total }
    }
}

public struct ReportChart: Equatable, Sendable {
    public var title: String
    public var points: [ChartPoint]
    /// Optional shaded target band.
    public var band: ClosedRange<Double>?
    /// Maximum points drawn; longer series are downsampled.
    public var maxPoints: Int

    public init(title: String, points: [ChartPoint], band: ClosedRange<Double>? = nil, maxPoints: Int = 120) {
        self.title = title
        self.points = points
        self.band = band
        self.maxPoints = maxPoints
    }

    public var plottedPoints: [ChartPoint] { ChartSeries.downsample(points, maxPoints: maxPoints) }
}

/// Assigns measured fragments to pages. The renderer measures text with the
/// platform's text system and asks this type where page breaks go.
public enum ReportLayout {
    public struct Fragment: Equatable, Sendable {
        public var height: Double
        /// Keep on the same page as the next fragment (headings, table headers).
        public var keepWithNext: Bool
        public init(height: Double, keepWithNext: Bool = false) {
            self.height = height
            self.keepWithNext = keepWithNext
        }
    }

    /// Returns fragment indices per page. A fragment taller than a page gets a
    /// page of its own (the renderer clips it). A "keep with next" run moves to
    /// a new page together when it doesn't fit, unless the run alone is taller
    /// than a page.
    public static func paginate(_ fragments: [Fragment], pageHeight: Double) -> [[Int]] {
        guard pageHeight > 0 else { return [Array(fragments.indices)] }
        var pages: [[Int]] = []
        var current: [Int] = []
        var used = 0.0
        var index = 0
        while index < fragments.count {
            // The run: this fragment plus any following it via keepWithNext.
            var end = index
            while end < fragments.count - 1 && fragments[end].keepWithNext { end += 1 }
            let runHeight = fragments[index...end].reduce(0) { $0 + $1.height }
            if used + runHeight <= pageHeight || current.isEmpty && runHeight > pageHeight {
                if runHeight > pageHeight && !current.isEmpty {
                    pages.append(current); current = []; used = 0
                }
                // Place the run; if it's taller than a page, split it fragment by fragment.
                for i in index...end {
                    if used + fragments[i].height > pageHeight && !current.isEmpty {
                        pages.append(current); current = []; used = 0
                    }
                    current.append(i)
                    used += fragments[i].height
                }
            } else {
                pages.append(current)
                current = []
                used = 0
                continue
            }
            index = end + 1
        }
        if !current.isEmpty { pages.append(current) }
        return pages
    }
}
