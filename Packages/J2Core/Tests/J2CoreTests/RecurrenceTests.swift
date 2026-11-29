import XCTest
@testable import J2Core

final class RecurrenceTests: XCTestCase {
    var calendar: Calendar!

    override func setUp() {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2 // Monday
        calendar.locale = Locale(identifier: "en_GB")
    }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func components(_ date: Date) -> [Int] {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return [c.year!, c.month!, c.day!, c.hour!, c.minute!]
    }

    func testDailyInterval() {
        let anchor = date(2026, 1, 1)
        let next = RecurrenceEngine.nextOccurrence(after: anchor, rule: .daily(every: 3), anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!), [2026, 1, 4, 9, 0])
        let list = RecurrenceEngine.occurrences(of: .daily(every: 3), anchor: anchor, from: anchor, to: date(2026, 1, 13, 23), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[2] }, [1, 4, 7, 10, 13])
    }

    func testOccurrenceBeforeAnchorIsNeverReturned() {
        let anchor = date(2026, 3, 10)
        let next = RecurrenceEngine.nextOccurrence(after: date(2026, 1, 1), rule: .weekly(), anchor: anchor, calendar: calendar)
        XCTAssertEqual(next, anchor)
    }

    func testDailyAcrossSpringDSTKeepsLocalTime() {
        // UK clocks go forward on 29 March 2026.
        let anchor = date(2026, 3, 27, 8, 30)
        let list = RecurrenceEngine.occurrences(of: .daily(), anchor: anchor, from: anchor, to: date(2026, 3, 31, 23), calendar: calendar)
        XCTAssertEqual(list.count, 5)
        XCTAssertTrue(list.allSatisfy { components($0)[3] == 8 && components($0)[4] == 30 })
        // The interval across the change is 23 hours, not 24.
        XCTAssertEqual(list[2].timeIntervalSince(list[1]), 23 * 3600)
    }

    func testDailyAcrossAutumnDST() {
        let anchor = date(2026, 10, 24, 21, 0)
        let list = RecurrenceEngine.occurrences(of: .daily(), anchor: anchor, from: anchor, to: date(2026, 10, 27, 23), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[3] }, [21, 21, 21, 21])
        // UK clocks go back on 25 October 2026.
        XCTAssertEqual(list[1].timeIntervalSince(list[0]), 25 * 3600)
        XCTAssertEqual(list[2].timeIntervalSince(list[1]), 24 * 3600)
    }

    func testReminderTimeInsideSkippedHour() {
        // 01:30 doesn't exist on 29 March 2026 in London; the engine must still produce a date that day.
        let anchor = date(2026, 3, 28, 1, 30)
        let next = RecurrenceEngine.nextOccurrence(after: anchor, rule: .daily(), anchor: anchor, calendar: calendar)
        XCTAssertNotNil(next)
        XCTAssertEqual(components(next!)[2], 29)
    }

    func testWeeklyDefaultsToAnchorWeekday() {
        let anchor = date(2026, 11, 28) // Saturday
        let list = RecurrenceEngine.occurrences(of: .weekly(), anchor: anchor, from: anchor, to: date(2026, 12, 31), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[2] }, [28, 5, 12, 19, 26])
        XCTAssertTrue(list.allSatisfy { calendar.component(.weekday, from: $0) == 7 })
    }

    func testWeeklyMultipleDaysWithInterval() {
        let anchor = date(2026, 11, 2) // Monday
        // Every 2 weeks on Monday and Thursday
        let rule = RecurrenceRule.weekly(every: 2, on: [2, 5])
        let list = RecurrenceEngine.occurrences(of: rule, anchor: anchor, from: anchor, to: date(2026, 11, 30, 23), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[2] }, [2, 5, 16, 19, 30])
        XCTAssertTrue(rule.isAdvanced)
    }

    func testWeeklyAcrossYearBoundary() {
        let anchor = date(2026, 12, 24)
        let list = RecurrenceEngine.occurrences(of: .weekly(), anchor: anchor, from: anchor, to: date(2027, 1, 15), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[0...2].map { $0 } }, [[2026, 12, 24], [2026, 12, 31], [2027, 1, 7], [2027, 1, 14]])
    }

    func testMonthlyClampsToMonthEnd() {
        let anchor = date(2026, 1, 31)
        let list = RecurrenceEngine.occurrences(of: .monthly(), anchor: anchor, from: anchor, to: date(2026, 6, 30, 23), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[1...2].map { $0 } }, [[1, 31], [2, 28], [3, 31], [4, 30], [5, 31], [6, 30]])
    }

    func testMonthlyLeapYear() {
        let anchor = date(2028, 1, 30)
        let next = RecurrenceEngine.nextOccurrence(after: anchor, rule: .monthly(), anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!)[0...2].map { $0 }, [2028, 2, 29])
    }

    func testMonthlyExplicitDayAndInterval() {
        let anchor = date(2026, 1, 10)
        let rule = RecurrenceRule.monthly(every: 3, day: 15)
        let list = RecurrenceEngine.occurrences(of: rule, anchor: anchor, from: anchor, to: date(2026, 12, 31), calendar: calendar)
        XCTAssertEqual(list.map { components($0)[1] }, [1, 4, 7, 10])
        XCTAssertTrue(list.allSatisfy { components($0)[2] == 15 })
    }

    func testScheduleBasisEarlyCompletionKeepsSchedule() {
        let anchor = date(2026, 11, 7) // Saturday
        let due = date(2026, 11, 14)
        let completed = date(2026, 11, 13, 18) // Friday, a day early
        let next = RecurrenceEngine.nextDue(afterCompletion: completed, previousDue: due, rule: .weekly(), anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!)[1...2].map { $0 }, [11, 21])
    }

    func testScheduleBasisLateCompletionSkipsMissed() {
        let anchor = date(2026, 11, 7)
        let due = date(2026, 11, 14)
        let completed = date(2026, 11, 24, 10) // ten days late
        let next = RecurrenceEngine.nextDue(afterCompletion: completed, previousDue: due, rule: .weekly(), anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!)[1...2].map { $0 }, [11, 28])
    }

    func testScheduleBasisCompletionOnDueDayAfterDueTime() {
        let anchor = date(2026, 11, 7)
        let due = date(2026, 11, 14, 9)
        let completed = date(2026, 11, 14, 20)
        let next = RecurrenceEngine.nextDue(afterCompletion: completed, previousDue: due, rule: .weekly(), anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!), [2026, 11, 21, 9, 0])
    }

    func testAfterCompletionBasis() {
        let anchor = date(2026, 1, 1, 10)
        let rule = RecurrenceRule(frequency: .weekly, interval: 4, basis: .afterCompletion)
        let next = RecurrenceEngine.nextDue(afterCompletion: date(2026, 2, 10, 19), previousDue: date(2026, 1, 29), rule: rule, anchor: anchor, calendar: calendar)
        XCTAssertEqual(components(next!), [2026, 3, 10, 10, 0])
        XCTAssertTrue(rule.isAdvanced)
    }

    func testRuleClampsInvalidValues() {
        let rule = RecurrenceRule(frequency: .daily, interval: 0, weekdays: [0, 8, 3], dayOfMonth: 40)
        XCTAssertEqual(rule.interval, 1)
        XCTAssertEqual(rule.weekdays, [3])
        XCTAssertEqual(rule.dayOfMonth, 31)
        XCTAssertFalse(RecurrenceRule.weekly(every: 2).isAdvanced)
    }

    func testSummaryText() {
        XCTAssertEqual(RecurrenceRule.daily().summary(calendar: calendar), "Every day")
        XCTAssertEqual(RecurrenceRule.weekly(every: 2, on: [1, 2]).summary(calendar: calendar), "Every 2 weeks on Mon, Sun")
        XCTAssertEqual(RecurrenceRule.monthly(day: 1).summary(calendar: calendar), "Every month on day 1")
    }

    func testDueStatus() {
        let now = date(2026, 11, 28, 12)
        XCTAssertEqual(DueStatus.of(due: date(2026, 11, 28, 23), now: now, calendar: calendar), .dueToday)
        XCTAssertEqual(DueStatus.of(due: date(2026, 11, 28, 1), now: now, calendar: calendar), .dueToday)
        XCTAssertEqual(DueStatus.of(due: date(2026, 11, 26), now: now, calendar: calendar), .overdue(days: 2))
        XCTAssertEqual(DueStatus.of(due: date(2026, 11, 29), now: now, calendar: calendar), .upcoming(days: 1))
        XCTAssertEqual(DueStatus.overdue(days: 1).label, "1 day overdue")
    }

    func testRuleCodableRoundTrip() throws {
        let rule = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [2, 4, 6], basis: .afterCompletion)
        let data = try JSONEncoder().encode(rule)
        XCTAssertEqual(try JSONDecoder().decode(RecurrenceRule.self, from: data), rule)
    }

    func testOccurrencesRespectsLimit() {
        let anchor = date(2020, 1, 1)
        let list = RecurrenceEngine.occurrences(of: .daily(), anchor: anchor, from: anchor, to: date(2030, 1, 1), calendar: calendar, limit: 100)
        XCTAssertEqual(list.count, 100)
    }

    func testLongHistoryPerformance() {
        let anchor = date(2016, 1, 1)
        // ~3,650 daily occurrences over ten years.
        assertCompletes(within: 5) {
            _ = RecurrenceEngine.occurrences(of: .daily(), anchor: anchor, from: anchor, to: date(2026, 1, 1), calendar: calendar, limit: 5000)
        }
    }

    // MARK: Reminder planning

    func testReminderPlannerRespectsSystemLimit() {
        let now = date(2026, 11, 28, 8)
        let candidates = (0..<30).map { index in
            ReminderCandidate(taskID: UUID(), title: "Task \(index)", subtitle: "Project A", nextDue: date(2026, 11, 29), rule: .daily(), anchor: date(2026, 11, 1))
        }
        let plan = ReminderPlanner.plan(candidates, now: now, limit: 200, calendar: calendar)
        XCTAssertEqual(plan.count, ReminderPlanner.systemPendingLimit)
        XCTAssertEqual(Set(plan.map(\.identifier)).count, plan.count, "identifiers must be unique")
        XCTAssertEqual(plan, plan.sorted { $0.fireDate < $1.fireDate || ($0.fireDate == $1.fireDate && $0.identifier < $1.identifier) })
    }

    func testReminderPlannerOverdueFiresSoonOnce() {
        let now = date(2026, 11, 28, 8)
        let id = UUID()
        let candidate = ReminderCandidate(taskID: id, title: "Weekly review", subtitle: "Project B", nextDue: date(2026, 11, 20), rule: .weekly(), anchor: date(2026, 11, 6))
        let plan = ReminderPlanner.plan([candidate], now: now, perTaskLimit: 3, calendar: calendar)
        XCTAssertEqual(plan.first?.fireDate, now.addingTimeInterval(60))
        XCTAssertTrue(plan.first!.body.contains("Overdue"))
        XCTAssertEqual(plan.filter { $0.fireDate <= now.addingTimeInterval(60) }.count, 1)
    }

    func testReminderPlannerLeadTimeAndOneOff() {
        let now = date(2026, 11, 28, 8)
        let candidate = ReminderCandidate(taskID: UUID(), title: "Service", subtitle: "Project A", nextDue: date(2026, 12, 5, 10), rule: nil, anchor: date(2026, 12, 5, 10), leadMinutes: 60)
        let plan = ReminderPlanner.plan([candidate], now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(components(plan[0].fireDate), [2026, 12, 5, 9, 0])
    }

    func testReminderPlannerIdentifiersAreDeterministic() {
        let now = date(2026, 11, 28, 8)
        let candidate = ReminderCandidate(taskID: UUID(), title: "Daily check", subtitle: "Project C", nextDue: date(2026, 11, 29), rule: .daily(), anchor: date(2026, 11, 1))
        XCTAssertEqual(ReminderPlanner.plan([candidate], now: now, calendar: calendar), ReminderPlanner.plan([candidate], now: now, calendar: calendar))
    }
}
