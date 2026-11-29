import Foundation

/// A task that may need local notifications.
public struct ReminderCandidate: Hashable, Sendable {
    public var taskID: UUID
    public var title: String
    public var subtitle: String
    public var nextDue: Date
    public var rule: RecurrenceRule?
    public var anchor: Date
    /// Minutes before the due time to fire (0 = at due time).
    public var leadMinutes: Int

    public init(taskID: UUID, title: String, subtitle: String, nextDue: Date, rule: RecurrenceRule?, anchor: Date, leadMinutes: Int = 0) {
        self.taskID = taskID
        self.title = title
        self.subtitle = subtitle
        self.nextDue = nextDue
        self.rule = rule
        self.anchor = anchor
        self.leadMinutes = max(0, leadMinutes)
    }
}

public struct PlannedReminder: Hashable, Sendable {
    public var identifier: String
    public var taskID: UUID
    public var fireDate: Date
    public var dueDate: Date
    public var title: String
    public var body: String
}

/// Plans local notifications within iOS's limit of 64 pending requests per app.
///
/// The planner expands each task's upcoming occurrences, keeps the soonest
/// `limit` across all tasks, and produces deterministic identifiers so a
/// re-plan replaces rather than duplicates requests. Overdue tasks receive a
/// single reminder shortly after `now`.
public enum ReminderPlanner {
    public static let systemPendingLimit = 64
    /// Default identifier prefix. Pass your own (e.g. "myapp.task.") so the
    /// scheduler only ever removes the app's own requests.
    public static let defaultIdentifierPrefix = "j2.task."

    public static func plan(_ candidates: [ReminderCandidate], now: Date, horizonDays: Int = 60, perTaskLimit: Int = 8, limit: Int = 60, identifierPrefix: String = defaultIdentifierPrefix, calendar: Calendar = .current) -> [PlannedReminder] {
        let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) ?? now
        var all: [PlannedReminder] = []
        for candidate in candidates {
            var dues: [Date] = [candidate.nextDue]
            if let rule = candidate.rule, rule.basis == .schedule {
                var cursor = candidate.nextDue
                while dues.count < perTaskLimit,
                      let next = RecurrenceEngine.nextOccurrence(after: cursor, rule: rule, anchor: candidate.anchor, calendar: calendar),
                      next <= horizon {
                    dues.append(next)
                    cursor = next
                }
            }
            for due in dues {
                var fire = calendar.date(byAdding: .minute, value: -candidate.leadMinutes, to: due) ?? due
                if fire <= now {
                    // Only the overdue (or imminent) first reminder is kept, fired soon.
                    guard due == candidate.nextDue else { continue }
                    fire = now.addingTimeInterval(60)
                }
                guard fire <= horizon else { continue }
                let stamp = Int(due.timeIntervalSince1970)
                all.append(PlannedReminder(
                    identifier: "\(identifierPrefix)\(candidate.taskID.uuidString).\(stamp)",
                    taskID: candidate.taskID,
                    fireDate: fire,
                    dueDate: due,
                    title: candidate.title,
                    body: due <= now ? "\(candidate.subtitle) · Overdue" : candidate.subtitle
                ))
            }
        }
        let cappedLimit = min(limit, systemPendingLimit)
        return Array(all.sorted { ($0.fireDate, $0.identifier) < ($1.fireDate, $1.identifier) }.prefix(cappedLimit))
    }
}
