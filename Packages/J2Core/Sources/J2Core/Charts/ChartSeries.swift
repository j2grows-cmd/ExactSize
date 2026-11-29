import Foundation

/// One plotted value. `value == nil` marks a gap (not measured), which charts
/// should render as a break in the line rather than as zero.
public struct ChartPoint: Hashable, Sendable, Identifiable {
    public var date: Date
    public var value: Double?

    public init(date: Date, value: Double?) {
        self.date = date
        self.value = value
    }

    public var id: Date { date }
}

/// Data preparation for charts and PDF reports. Pure functions; the UI layer
/// (Swift Charts or the PDF renderer) only draws.
public enum ChartSeries {
    /// Splits at gaps so lines aren't drawn across missing values.
    public static func segments(_ points: [ChartPoint]) -> [[ChartPoint]] {
        var result: [[ChartPoint]] = []
        var current: [ChartPoint] = []
        for point in points.sorted(by: { $0.date < $1.date }) {
            if point.value == nil {
                if !current.isEmpty { result.append(current); current = [] }
            } else {
                current.append(point)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Reduces a long history to at most `maxPoints` by bucketing in time and
    /// averaging each bucket. Keeps the first and last measurements exactly.
    public static func downsample(_ points: [ChartPoint], maxPoints: Int) -> [ChartPoint] {
        let measured = points.filter { $0.value != nil }.sorted { $0.date < $1.date }
        guard maxPoints >= 2, measured.count > maxPoints,
              let first = measured.first, let last = measured.last else { return measured }
        let span = last.date.timeIntervalSince(first.date)
        guard span > 0 else { return Array(measured.suffix(maxPoints)) }
        let bucketCount = max(maxPoints - 2, 1)
        var sums = Array(repeating: 0.0, count: bucketCount)
        var dateSums = Array(repeating: 0.0, count: bucketCount)
        var counts = Array(repeating: 0, count: bucketCount)
        for point in measured.dropFirst().dropLast() {
            let fraction = point.date.timeIntervalSince(first.date) / span
            let index = min(bucketCount - 1, max(0, Int(fraction * Double(bucketCount))))
            sums[index] += point.value ?? 0
            dateSums[index] += point.date.timeIntervalSinceReferenceDate
            counts[index] += 1
        }
        var result = [first]
        for index in 0..<bucketCount where counts[index] > 0 {
            let n = Double(counts[index])
            result.append(ChartPoint(date: Date(timeIntervalSinceReferenceDate: dateSums[index] / n), value: sums[index] / n))
        }
        result.append(last)
        return result
    }

    /// Number of events per calendar day for the `days` days ending on `end`
    /// (inclusive), oldest first. Days without events are present with 0.
    public static func dailyCounts(_ dates: [Date], days: Int, endingOn end: Date, calendar: Calendar = .current) -> [ChartPoint] {
        guard days > 0 else { return [] }
        let lastDay = calendar.startOfDay(for: end)
        guard let firstDay = calendar.date(byAdding: .day, value: -(days - 1), to: lastDay) else { return [] }
        var counts: [Date: Int] = [:]
        for date in dates {
            let day = calendar.startOfDay(for: date)
            if day >= firstDay && day <= lastDay { counts[day, default: 0] += 1 }
        }
        return (0..<days).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: firstDay).map { ChartPoint(date: $0, value: Double(counts[$0] ?? 0)) }
        }
    }

    /// A y-axis domain that contains every value and the optional target band,
    /// with padding, and never collapses to zero height.
    public static func yDomain(_ points: [ChartPoint], including band: ClosedRange<Double>? = nil, padding: Double = 0.08) -> ClosedRange<Double> {
        var values = points.compactMap(\.value)
        if let band { values += [band.lowerBound, band.upperBound] }
        guard var low = values.min(), var high = values.max() else { return 0...1 }
        if high - low < 1e-9 {
            let pad = max(abs(high) * 0.1, 1)
            return (low - pad)...(high + pad)
        }
        let pad = (high - low) * padding
        low -= pad
        high += pad
        return low...high
    }

    /// Round tick values ("nice numbers") across `domain`, about `count` of them.
    public static func ticks(for domain: ClosedRange<Double>, count: Int = 4) -> [Double] {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, count > 0 else { return [domain.lowerBound] }
        let rough = span / Double(count)
        let magnitude = pow(10, floor(log10(rough)))
        let step = [1.0, 2, 2.5, 5, 10].map { $0 * magnitude }.first { $0 >= rough } ?? 10 * magnitude
        // Multiply rather than accumulate, then round to the step's precision,
        // so labels read 0.6 rather than 0.6000000000000001.
        let decimals = max(0, Int(-floor(log10(step))) + 2)
        let scale = pow(10, Double(decimals))
        let first = Int(ceil(domain.lowerBound / step - 1e-9))
        let last = Int(floor(domain.upperBound / step + 1e-9))
        guard first <= last else { return [] }
        return (first...last).map { index in
            let value = (Double(index) * step * scale).rounded() / scale
            return value == 0 ? 0 : value
        }
    }
}
