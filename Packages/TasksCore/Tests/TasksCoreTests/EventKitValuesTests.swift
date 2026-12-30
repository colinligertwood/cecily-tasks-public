import EventKit
import Foundation
import Testing

@testable import TasksCore

/// Calendar's own values as the app's: repeat rules, and links that show an event in Calendar.
struct EventKitValuesTests {
    @Test func aWeeklyRuleReadsAsTheSameRecurrence() {
        let rule = EKRecurrenceRule(
            recurrenceWith: .weekly, interval: 2, daysOfTheWeek: [EKRecurrenceDayOfWeek(.tuesday), EKRecurrenceDayOfWeek(.thursday)],
            daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil,
            end: EKRecurrenceEnd(occurrenceCount: 6))
        let recurrence = Recurrence(rule)
        #expect(recurrence.frequency == .weekly)
        #expect(recurrence.interval == 2)
        #expect(recurrence.byDay.map(\.weekday) == [.tuesday, .thursday])
        #expect(recurrence.end == .count(6))
    }

    @Test func aLinkNamesAnOccurrenceByItsStart() throws {
        let start = try #require(ISO8601DateFormatter().date(from: "2026-11-05T15:00:00Z"))
        let london = try #require(TimeZone(identifier: "Europe/London"))
        #expect(
            CalendarLink.show(identifier: "ABC", start: start, isAllDay: false, isOccurrence: true, in: london)?.absoluteString
                == "ical://ekevent/20261105T150000Z/ABC?method=show&options=more")
        #expect(
            CalendarLink.show(identifier: "ABC", start: start, isAllDay: true, isOccurrence: true, in: london)?.absoluteString
                == "ical://ekevent/20261105/ABC?method=show&options=more")
        #expect(
            CalendarLink.show(identifier: "ABC", start: start, isAllDay: false, isOccurrence: false, in: london)?.absoluteString
                == "ical://ekevent/ABC?method=show&options=more")
        #expect(CalendarLink.show(identifier: "", start: start, isAllDay: false, isOccurrence: false) == nil)
    }
}
