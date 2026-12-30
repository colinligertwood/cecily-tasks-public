import Foundation
import Testing

@testable import TasksCore

/// Where a day's events are when the day is drawn to scale.
struct DayLayoutTests {
    static let day = LocalDate(2026, 10, 26)
    static let calendar = CalendarEventsTests.calendar

    /// An event from `start` to `end`, in hours from the day's midnight.
    static func event(_ title: String, _ start: Double, _ end: Double) -> CalendarEvent {
        let midnight = day.date(in: calendar)
        return CalendarEvent(
            id: title, title: title, start: midnight.addingTimeInterval(start * 3600), end: midnight.addingTimeInterval(end * 3600),
            isAllDay: false, calendarID: "home", reach: .always, in: calendar)
    }

    static func layout(_ events: [CalendarEvent], now: Date? = nil) -> DayLayout {
        DayLayout(events, on: day, hours: DayLayout.hours(of: events, on: day, in: calendar), now: now, least: 0.4, indent: 0.1, in: calendar)
    }

    struct HoursCase: CustomTestStringConvertible, Sendable {
        let name: String
        let times: [(Double, Double)]
        let hours: ClosedRange<Int>
        var testDescription: String { name }
    }

    @Test(arguments: [
        HoursCase(name: "nothing on", times: [], hours: 8...18),
        HoursCase(name: "within the usual hours", times: [(9, 10), (16.5, 18)], hours: 8...18),
        HoursCase(name: "an early start", times: [(6.5, 7)], hours: 6...18),
        HoursCase(name: "a late end", times: [(19, 20.25)], hours: 8...21),
        HoursCase(name: "to midnight", times: [(22, 24)], hours: 8...24),
        HoursCase(name: "past midnight", times: [(20, 26)], hours: 8...21),
        HoursCase(name: "from the day before to the early morning", times: [(-3, 1)], hours: 0...18),
        HoursCase(name: "from the day before to the usual hours", times: [(-3, 8.5)], hours: 8...18),
        HoursCase(name: "from the day before to the evening", times: [(-9, 20)], hours: 8...20),
        HoursCase(name: "from the day before to just after midnight", times: [(-3, 0.005)], hours: 0...18),
        HoursCase(name: "through the whole day", times: [(-3, 30)], hours: 8...18),
        HoursCase(name: "midnight to midnight", times: [(0, 24)], hours: 8...18),
    ])
    func theHoursStretchToShowEveryEvent(_ example: HoursCase) {
        let events = example.times.map { Self.event("\($0.0)", $0.0, $0.1) }
        #expect(DayLayout.hours(of: events, on: Self.day, in: Self.calendar) == example.hours)
    }

    struct PlaceCase: CustomTestStringConvertible, Sendable {
        let name: String
        let times: [(Double, Double)]
        /// Each block's start, end, and left edge.
        let blocks: [[Double]]
        var testDescription: String { name }
    }

    @Test(arguments: [
        PlaceCase(name: "one", times: [(10, 11)], blocks: [[10, 11, 0]]),
        PlaceCase(name: "from the day before to the evening", times: [(-9, 20)], blocks: [[8, 20, 0]]),
        PlaceCase(name: "one with no length, as the hours start", times: [(8, 8)], blocks: [[8, 8.4, 0]]),
        PlaceCase(name: "one with no length that stretches the hours", times: [(7, 7)], blocks: [[7, 7.4, 0]]),
        PlaceCase(name: "back to back", times: [(10, 11), (11, 12)], blocks: [[10, 11, 0], [11, 12, 0]]),
        PlaceCase(name: "a short one, drawn longer", times: [(10, 10.25)], blocks: [[10, 10.4, 0]]),
        PlaceCase(name: "a short one at the day's end", times: [(17.75, 18)], blocks: [[17.6, 18, 0]]),
        PlaceCase(name: "short ones in a row", times: [(10, 10.25), (10.25, 10.5)], blocks: [[10, 10.4, 0], [10.25, 10.65, 0.5]]),
        PlaceCase(name: "one during another", times: [(9, 17), (10, 11), (13, 14)], blocks: [[9, 17, 0], [10, 11, 0.1], [13, 14, 0.1]]),
        PlaceCase(
            name: "each during the last", times: [(9, 12), (10, 13), (11, 14)], blocks: [[9, 12, 0], [10, 13, 0.1], [11, 14, 0.2]]),
        PlaceCase(
            name: "after one that has ended", times: [(9, 11), (10, 13), (12, 14)], blocks: [[9, 11, 0], [10, 13, 0.1], [12, 14, 0.2]]),
        PlaceCase(name: "two together, the longer under", times: [(10, 11), (10, 12)], blocks: [[10, 12, 0], [10, 11, 0.5]]),
        PlaceCase(
            name: "one over two together", times: [(10, 13), (10, 12), (11, 12)], blocks: [[10, 13, 0], [10, 12, 0.5], [11, 12, 0.6]]),
        PlaceCase(
            name: "one after the shorter of two", times: [(10, 13), (10, 11), (12, 13)],
            blocks: [[10, 13, 0], [10, 11, 0.5], [12, 13, 0.1]]),
        PlaceCase(name: "three together", times: [(10, 11), (10, 12), (10, 13)], blocks: [[10, 13, 0], [10, 12, 0.33], [10, 11, 0.67]]),
        PlaceCase(
            name: "five together", times: [(10, 11), (10, 12), (10, 13), (10, 14), (10, 15)],
            blocks: [[10, 15, 0], [10, 14, 0.2], [10, 13, 0.4], [10, 12, 0.6], [10, 11, 0.8]]),
        PlaceCase(name: "from the day before", times: [(-3, 9)], blocks: [[8, 9, 0]]),
        PlaceCase(name: "from the day before to the early morning", times: [(-3, 1)], blocks: [[0, 1, 0]]),
        PlaceCase(name: "to an hour before midnight", times: [(0, 23)], blocks: [[0, 23, 0]]),
    ])
    func eventsThatOverlapLieOverOneAnother(_ example: PlaceCase) {
        let blocks = Self.layout(example.times.enumerated().map { Self.event("Event \($0)", $1.0, $1.1) }).blocks
        let found = blocks.map { [$0.start, $0.end, $0.left] }
        #expect(found.map { $0.map { ($0 * 100).rounded() / 100 } } == example.blocks)
    }

    /// Events' times, and where the first is drawn to when it has room for 0.6 of an hour and needs
    /// 0.4.
    @Test(
        arguments: [
            ([(10, 10.25)], 10.6), ([(10, 10.25), (10.5, 11)], 10.5), ([(10, 10.25), (10.25, 11)], 10.6), ([(10, 10.25), (11, 12)], 10.6),
            ([(10, 11)], 11), ([(17.5, 17.75)], 18),
        ] as [([(Double, Double)], Double)])
    func aShortEventHasMoreRoomUntilTheNext(times: [(Double, Double)], end: Double) throws {
        let events = times.map { Self.event("\($0.0)", $0.0, $0.1) }
        let layout = DayLayout(events, on: Self.day, hours: 8...18, least: 0.4, roomy: 0.6, indent: 0.1, in: Self.calendar)
        let first = try #require(layout.blocks.first { $0.event == events[0] })
        #expect(abs(first.end - end) < 0.001)
    }

    @Test(arguments: [(7, nil), (8, 8), (13.25, 13.25), (18, 18), (20, nil), (26, nil)] as [(Double, Double?)])
    func nowIsThereOnlyInTheHours(time: Double, now: Double?) {
        let date = Self.day.date(in: Self.calendar).addingTimeInterval(time * 3600)
        #expect(Self.layout([], now: date).now == now)
    }

    @Test(arguments: [(0, 24), (0, 24 - 1 / 60), (-3, 30), (0, 30), (-24, 24)] as [(Double, Double)])
    func aTimedEventThatLastsTheDayIsWithTheAllDayOnes(start: Double, end: Double) {
        let event = Self.event("Conference", start, end)
        let layout = Self.layout([event, Self.event("Call", 9, 10)])
        #expect(layout.allDay == [event])
        #expect(layout.blocks.map(\.event.title) == ["Call"])
        #expect(layout.hours == DayLayout.usualHours)
    }

    @Test func allDayEventsAreApart() {
        let bins = CalendarEventsTests.event("Bin day", day: 0)
        let layout = Self.layout([bins, Self.event("Call", 9, 10)])
        #expect(layout.allDay == [bins])
        #expect(layout.blocks.map(\.event) == [Self.event("Call", 9, 10)])
        #expect(layout.now == nil)
    }
}
