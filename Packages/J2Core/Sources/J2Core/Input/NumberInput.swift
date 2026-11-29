import Foundation

public enum NumberInputError: Error, Equatable, Sendable, LocalizedError {
    case notANumber(String)
    case notFinite
    case outOfRange(value: Double, range: ClosedRange<Double>)

    public var errorDescription: String? {
        switch self {
        case .notANumber(let text): return "“\(text)” isn't a number."
        case .notFinite: return "Enter a finite number."
        case let .outOfRange(_, range):
            return "Enter a value between \(NumberFormatting.plain(range.lowerBound, places: 3)) and \(NumberFormatting.plain(range.upperBound, places: 3))."
        }
    }
}

/// Parses numbers typed by users.
///
/// - An empty (or whitespace-only) field returns `nil`: a *missing* value,
///   never coerced to zero.
/// - Both `.` and `,` are accepted as the decimal separator so people on any
///   locale can type quickly. Grouping separators are rejected to avoid
///   ambiguity ("1,000" vs "1,5").
public enum NumberInput {
    public static func parse(_ text: String) throws -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        var normalised = trimmed.replacingOccurrences(of: ",", with: ".")
        normalised = normalised.replacingOccurrences(of: "\u{2212}", with: "-") // minus sign
        let allowed = Set("0123456789.-+")
        guard normalised.allSatisfy({ allowed.contains($0) }),
              normalised.filter({ $0 == "." }).count <= 1 else {
            throw NumberInputError.notANumber(trimmed)
        }
        let signs = normalised.filter { $0 == "-" || $0 == "+" }
        if !signs.isEmpty {
            guard signs.count == 1, normalised.first == signs.first else { throw NumberInputError.notANumber(trimmed) }
        }
        guard let value = Double(normalised) else { throw NumberInputError.notANumber(trimmed) }
        guard value.isFinite else { throw NumberInputError.notFinite }
        return value
    }

    /// Parses and checks the value lies within `range` (inclusive).
    public static func parse(_ text: String, within range: ClosedRange<Double>) throws -> Double? {
        guard let value = try parse(text) else { return nil }
        guard range.contains(value) else { throw NumberInputError.outOfRange(value: value, range: range) }
        return value
    }
}

public enum Precision {
    /// Rounds half away from zero to `places` decimal places.
    public static func round(_ value: Double, places: Int) -> Double {
        guard places >= 0, value.isFinite else { return value }
        let factor = pow(10.0, Double(places))
        return (value * factor).rounded(.toNearestOrAwayFromZero) / factor
    }
}

public enum NumberFormatting {
    /// Locale-independent formatting for exports and file formats.
    public static func plain(_ value: Double, places: Int) -> String {
        let rounded = Precision.round(value, places: places)
        return String(format: "%.\(max(0, places))f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    }

    /// Locale-aware formatting for display.
    public static func display(_ value: Double, places: Int, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = max(0, places)
        formatter.maximumFractionDigits = max(0, places)
        return formatter.string(from: NSNumber(value: Precision.round(value, places: places))) ?? plain(value, places: places)
    }
}
