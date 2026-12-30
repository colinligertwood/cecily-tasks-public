import Foundation
import Testing

@testable import TasksCore

/// A month drawn as a calendar: where its days go, and what's on each.
struct MonthLayoutTests {
    /// It starts on a Friday.
    static let january = LocalDate(2027, 1, 1)

    /// An event on `day` for `days` days, at `hour`, or all day.
    private static func event(
        _ title: String, on day: LocalDate, days: Int = 1, hour: Int? = 9, in calendarID: String = "work", reach: CalendarReach = .always
    ) -> CalendarEvent {
        let start = day.date(in: .current, hour: hour ?? 0)
        let last = day.adding(days: days - 1)
        let end = hour.map { last.date(in: .current, hour: $0, minute: 30) } ?? last.adding(days: 1).date(in: .current)
        return CalendarEvent(
            id: "\(title) \(day)", title: title, start: start, end: end, isAllDay: hour == nil, calendarID: calendarID, reach: reach, in: .current)
    }

    private static func layout(_ events: [CalendarEvent] = [], weekStart: Int = 2) -> MonthLayout {
        MonthLayout(january, events: events, weekStart: weekStart)
    }

    /// A month, the day weeks start on, the first day drawn, and the last.
    @Test(arguments: [
        (LocalDate(2027, 1, 1), 2, LocalDate(2026, 12, 28), LocalDate(2027, 2, 7)),
        (LocalDate(2027, 1, 1), 1, LocalDate(2026, 12, 27), LocalDate(2027, 2, 6)),
        (LocalDate(2027, 2, 1), 2, LocalDate(2027, 2, 1), LocalDate(2027, 3, 14)),
        (LocalDate(2028, 2, 1), 2, LocalDate(2028, 1, 31), LocalDate(2028, 3, 12)),
    ])
    func everyMonthIsSixWholeWeeks(month: LocalDate, weekStart: Int, first: LocalDate, last: LocalDate) {
        let layout = MonthLayout(month.adding(days: 11), events: [], weekStart: weekStart)
        #expect(layout.first == month)
        #expect(layout.days.count == 42 && layout.days.first?.day == first && layout.days.last?.day == last)
        #expect(layout.days.filter(\.isInMonth).map(\.day) == (0..<DayRun.month(of: month).count).map { month.adding(days: $0) })
        #expect(MonthLayout.run(month, weekStart: weekStart) == DayRun(from: first, to: last))
    }

    @Test func aDayHasEachCalendarWithSomethingOnOnce() throws {
        let day = LocalDate(2027, 1, 18)
        let layout = Self.layout([
            Self.event("Review", on: day, hour: 13), Self.event("Stand-up", on: day), Self.event("Choir", on: day, hour: 18, in: "home"),
            Self.event("Holiday", on: day, hour: nil, in: "holidays"), Self.event("Hidden", on: day, in: "off", reach: .off),
        ])
        let shown = try #require(layout.days.first { $0.day == day })
        #expect(shown.calendars == ["holidays", "work", "home"], "in the order of the day's events")
        #expect(shown.eventCount == 4)
        #expect(layout.days.count { !$0.calendars.isEmpty } == 1)
    }

    @Test func anEventOfSeveralDaysIsOnEachOfThem() {
        let trip = Self.event("Trip", on: LocalDate(2026, 12, 31), days: 3, hour: nil)
        let call = Self.event("Call", on: LocalDate(2027, 1, 2), hour: 8)
        let night = Self.event("Night train", on: LocalDate(2027, 1, 1), days: 2, hour: 22)
        #expect(
            Self.layout([trip]).days.filter { $0.eventCount > 0 }.map(\.day) == [
                LocalDate(2026, 12, 31), LocalDate(2027, 1, 1), LocalDate(2027, 1, 2),
            ])
        let events = MonthLayout.events([night, call, trip], on: LocalDate(2027, 1, 2))
        #expect(events.map(\.title) == ["Trip", "Night train", "Call"], "all day first, then what started the day before")
    }

    @Test func theDaysOnEitherSideHaveTheirEventsToo() {
        let events = [
            Self.event("Party", on: LocalDate(2026, 12, 31)), Self.event("Groundhogs", on: LocalDate(2027, 2, 2)),
            Self.event("Too far", on: LocalDate(2027, 2, 8)),
        ]
        #expect(Self.layout(events).days.filter { $0.eventCount > 0 }.map(\.isInMonth) == [false, false])
    }

    @Test func theDaysThePageHasSomethingOnAreFilled() {
        let filled: Set = [LocalDate(2026, 12, 31), LocalDate(2027, 1, 18), LocalDate(2027, 2, 8)]
        let layout = MonthLayout(Self.january, events: [Self.event("Review", on: Self.january)], filled: filled, weekStart: 2)
        #expect(layout.days.filter(\.isFilled).map(\.day) == [LocalDate(2026, 12, 31), LocalDate(2027, 1, 18)], "those in its six weeks")
    }
}
