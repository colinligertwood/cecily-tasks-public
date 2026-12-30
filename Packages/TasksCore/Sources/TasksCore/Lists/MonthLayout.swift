import Foundation

/// A month as a calendar draws one: six whole weeks, so every month is as tall, with the days of the
/// months on either side that fill them, and on each day the calendars that have something on then, and
/// whether the page beside it does.
public struct MonthLayout: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let day: LocalDate
        /// The calendars with an event that day, each once, in the order of the day's events.
        public let calendars: [String]
        public let eventCount: Int
        /// Whether it's one of the month's own days, not one of the months on either side.
        public let isInMonth: Bool
        /// Whether the page beside the month has something of its own that day.
        public let isFilled: Bool
    }

    /// How many weeks it has.
    public static let weeks = 6

    /// The month's first day.
    public let first: LocalDate
    /// The days of the six weeks, in order.
    public let days: [Day]

    /// The month `month` is in, with those of `events` on its days, and `filled`, the days the page
    /// beside it has something on. Weeks start on `weekStart` (1 is Sunday).
    public init(
        _ month: LocalDate, events: [CalendarEvent], filled: Set<LocalDate> = [], weekStart: Int, in calendar: Calendar = .current
    ) {
        first = DayRun.month(of: month).first
        let shown = Self.run(month, weekStart: weekStart)
        let events = AgendaEvents.events(events, on: shown)
        days = (0..<shown.count).map { offset in
            let day = shown.first.adding(days: offset)
            let events = Self.events(events, on: day, in: calendar)
            let calendars = events.reduce(into: [String]()) { if !$0.contains($1.calendarID) { $0.append($1.calendarID) } }
            return Day(
                day: day, calendars: calendars, eventCount: events.count, isInMonth: day.month == month.month, isFilled: filled.contains(day))
        }
    }

    /// The days of the six weeks drawn for the month `month` is in. The first week has the month's
    /// first day.
    public static func run(_ month: LocalDate, weekStart: Int) -> DayRun {
        let start = DayRun.week(of: DayRun.month(of: month).first, weekStart: weekStart).first
        return DayRun(from: start, to: start.adding(days: weeks * 7 - 1))
    }

    /// Those of `events` on `day`, an event of several days among them on each: the ones that last
    /// all day first, then the rest by their start, then by title.
    public static func events(_ events: [CalendarEvent], on day: LocalDate, in calendar: Calendar = .current) -> [CalendarEvent] {
        events.filter { $0.firstDay <= day && $0.lastDay >= day }
            .map { (event: $0, fills: $0.fills(day, in: calendar)) }
            .sorted { a, b in
                if a.fills != b.fills { return a.fills }
                if a.event.start != b.event.start { return a.event.start < b.event.start }
                return a.event.title.localizedStandardCompare(b.event.title) == .orderedAscending
            }
            .map(\.event)
    }
}
