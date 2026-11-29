import Foundation

public enum RecurrenceFrequency: String, Codable, Sendable, CaseIterable, Identifiable {
    case daily
    case weekly
    case monthly

    public var id: String { rawValue }

    public var unitName: (singular: String, plural: String) {
        switch self {
        case .daily: return ("day", "days")
        case .weekly: return ("week", "weeks")
        case .monthly: return ("month", "months")
        }
    }
}

/// How the next due date is derived after a task is completed.
public enum RecurrenceBasis: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Fixed calendar schedule (e.g. every Saturday) regardless of completion time.
    case schedule
    /// Next due date is measured from when the task was actually completed
    /// (e.g. clean the filter 4 weeks after it was last cleaned).
    case afterCompletion

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .schedule: return "Fixed schedule"
        case .afterCompletion: return "After completion"
        }
    }
}

/// A recurrence rule. Weekdays use `Calendar` numbering (1 = Sunday … 7 = Saturday).
public struct RecurrenceRule: Hashable, Codable, Sendable {
    public var frequency: RecurrenceFrequency
    public var interval: Int
    public var weekdays: Set<Int>
    public var dayOfMonth: Int?
    public var basis: RecurrenceBasis

    public init(frequency: RecurrenceFrequency, interval: Int = 1, weekdays: Set<Int> = [], dayOfMonth: Int? = nil, basis: RecurrenceBasis = .schedule) {
        self.frequency = frequency
        self.interval = max(1, min(interval, 365))
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.dayOfMonth = dayOfMonth.map { max(1, min($0, 31)) }
        self.basis = basis
    }

    public static func daily(every interval: Int = 1) -> RecurrenceRule { RecurrenceRule(frequency: .daily, interval: interval) }
    public static func weekly(every interval: Int = 1, on weekdays: Set<Int> = []) -> RecurrenceRule { RecurrenceRule(frequency: .weekly, interval: interval, weekdays: weekdays) }
    public static func monthly(every interval: Int = 1, day: Int? = nil) -> RecurrenceRule { RecurrenceRule(frequency: .monthly, interval: interval, dayOfMonth: day) }

    /// Rules beyond a simple "every N days/weeks/months" are Pro features.
    public var isAdvanced: Bool {
        basis == .afterCompletion || weekdays.count > 1 || (frequency == .monthly && dayOfMonth != nil)
    }

    public func summary(calendar: Calendar = .current) -> String {
        let unit = frequency.unitName
        var text = interval == 1 ? "Every \(unit.singular)" : "Every \(interval) \(unit.plural)"
        switch frequency {
        case .weekly where !weekdays.isEmpty:
            let symbols = calendar.shortWeekdaySymbols
            let ordered = weekdays.sorted { calendar.weekdayOrder($0) < calendar.weekdayOrder($1) }
            text += " on " + ordered.map { symbols[$0 - 1] }.joined(separator: ", ")
        case .monthly where dayOfMonth != nil:
            text += " on day \(dayOfMonth!)"
        default:
            break
        }
        if basis == .afterCompletion { text += ", after completion" }
        return text
    }
}

extension Calendar {
    /// Position of a weekday relative to the calendar's first weekday (0-based).
    func weekdayOrder(_ weekday: Int) -> Int {
        (weekday - firstWeekday + 7) % 7
    }
}

public enum RecurrenceEngine {
    /// All occurrences of `rule` anchored at `anchor` (the first due date, whose
    /// time of day is preserved) that fall within `[start, end]`.
    public static func occurrences(of rule: RecurrenceRule, anchor: Date, from start: Date, to end: Date, calendar: Calendar = .current, limit: Int = 1000) -> [Date] {
        guard start <= end else { return [] }
        var results: [Date] = []
        var cursor = max(anchor, start)
        // Include an occurrence exactly at `start`.
        if let first = occurrence(onOrAfter: cursor, rule: rule, anchor: anchor, calendar: calendar), first <= end {
            results.append(first)
            cursor = first
        } else {
            return []
        }
        while results.count < limit, let next = nextOccurrence(after: cursor, rule: rule, anchor: anchor, calendar: calendar), next <= end {
            results.append(next)
            cursor = next
        }
        return results
    }

    /// First occurrence strictly after `date`.
    public static func nextOccurrence(after date: Date, rule: RecurrenceRule, anchor: Date, calendar: Calendar = .current) -> Date? {
        guard let candidate = occurrence(onOrAfter: date, rule: rule, anchor: anchor, calendar: calendar) else { return nil }
        if candidate > date { return candidate }
        // Same instant: move to the next day and search again.
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) else { return nil }
        return occurrence(onOrAfter: nextDay, rule: rule, anchor: anchor, calendar: calendar)
    }

    /// Next due date after a completion.
    ///
    /// - For `.schedule` rules, completing early does not pull the schedule
    ///   forward and completing late skips any missed occurrences.
    /// - For `.afterCompletion` rules, the interval is measured from the
    ///   completion date (keeping the anchor's time of day).
    public static func nextDue(afterCompletion completion: Date, previousDue: Date?, rule: RecurrenceRule, anchor: Date, calendar: Calendar = .current) -> Date? {
        switch rule.basis {
        case .afterCompletion:
            let component: Calendar.Component
            switch rule.frequency {
            case .daily: component = .day
            case .weekly: component = .weekOfYear
            case .monthly: component = .month
            }
            guard let advanced = calendar.date(byAdding: component, value: rule.interval, to: calendar.startOfDay(for: completion)) else { return nil }
            return applyingTime(of: anchor, to: advanced, calendar: calendar)
        case .schedule:
            let reference = max(previousDue ?? completion, completion)
            // Complete-on-the-due-day counts as satisfying that day.
            let endOfReferenceDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: reference)) ?? reference
            return nextOccurrence(after: endOfReferenceDay, rule: rule, anchor: anchor, calendar: calendar)
        }
    }

    // MARK: Internals

    static func applyingTime(of anchor: Date, to day: Date, calendar: Calendar) -> Date? {
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        return calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: day)
    }

    /// First occurrence whose instant is `>= date`.
    static func occurrence(onOrAfter date: Date, rule: RecurrenceRule, anchor: Date, calendar: Calendar) -> Date? {
        let anchorDay = calendar.startOfDay(for: anchor)
        var day = calendar.startOfDay(for: max(date, anchor))
        switch rule.frequency {
        case .daily:
            guard let elapsed = calendar.dateComponents([.day], from: anchorDay, to: day).day else { return nil }
            let remainder = elapsed % rule.interval
            if remainder != 0 {
                day = calendar.date(byAdding: .day, value: rule.interval - remainder, to: day) ?? day
            }
            for _ in 0..<2 {
                if let instant = applyingTime(of: anchor, to: day, calendar: calendar), instant >= date { return instant }
                day = calendar.date(byAdding: .day, value: rule.interval, to: day) ?? day
            }
            return nil
        case .weekly:
            let weekdays = rule.weekdays.isEmpty ? [calendar.component(.weekday, from: anchor)] : rule.weekdays
            guard let anchorWeek = calendar.dateInterval(of: .weekOfYear, for: anchorDay)?.start else { return nil }
            let maxDays = 7 * rule.interval + 14
            for _ in 0...maxDays {
                if let week = calendar.dateInterval(of: .weekOfYear, for: day)?.start,
                   let days = calendar.dateComponents([.day], from: anchorWeek, to: week).day {
                    let weeks = Int((Double(days) / 7).rounded())
                    if weeks % rule.interval == 0, weekdays.contains(calendar.component(.weekday, from: day)),
                       let instant = applyingTime(of: anchor, to: day, calendar: calendar), instant >= date {
                        return instant
                    }
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
                day = next
            }
            return nil
        case .monthly:
            let targetDay = rule.dayOfMonth ?? calendar.component(.day, from: anchor)
            guard let anchorMonth = calendar.dateInterval(of: .month, for: anchorDay)?.start,
                  var month = calendar.dateInterval(of: .month, for: day)?.start else { return nil }
            for _ in 0...(12 * rule.interval + 2) {
                if let months = calendar.dateComponents([.month], from: anchorMonth, to: month).month,
                   months % rule.interval == 0,
                   let range = calendar.range(of: .day, in: .month, for: month) {
                    let clamped = min(targetDay, range.count)
                    if let candidateDay = calendar.date(byAdding: .day, value: clamped - 1, to: month),
                       candidateDay >= anchorDay,
                       let instant = applyingTime(of: anchor, to: candidateDay, calendar: calendar), instant >= date {
                        return instant
                    }
                }
                guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { return nil }
                month = next
            }
            return nil
        }
    }
}

// MARK: - Due status

public enum DueStatus: Equatable, Sendable {
    case overdue(days: Int)
    case dueToday
    case upcoming(days: Int)

    public static func of(due: Date, now: Date = Date(), calendar: Calendar = .current) -> DueStatus {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        if days < 0 { return .overdue(days: -days) }
        if days == 0 { return .dueToday }
        return .upcoming(days: days)
    }

    public var isOverdue: Bool { if case .overdue = self { return true } else { return false } }

    public var label: String {
        switch self {
        case .overdue(let days): return days == 1 ? "1 day overdue" : "\(days) days overdue"
        case .dueToday: return "Due today"
        case .upcoming(let days): return days == 1 ? "Due tomorrow" : "Due in \(days) days"
        }
    }
}
