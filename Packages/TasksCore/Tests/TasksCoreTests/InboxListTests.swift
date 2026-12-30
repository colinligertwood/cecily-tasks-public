import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// The Inbox's groups by when things came in, and when it was last emptied.
@MainActor
struct InboxListTests {
    /// Tuesday 27 October 2026; weeks start on Monday.
    static let today = LocalDate(2026, 10, 27)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }()
    static let boundary = DayBoundary()
    let context = try! ModelContext.inMemory()

    func item(captured day: LocalDate, hour: Int = 12) -> Item {
        let item = Item(title: "Call Sam")
        item.createdAt = day.date(in: Self.calendar, hour: hour)
        context.insert(item)
        return item
    }

    @Test(arguments: [
        (0, 12, InboxList.Period.today), (0, 5, .today), (1, 3, .today), (-1, 12, .yesterday), (0, 3, .yesterday),
        (-2, 12, .previousWeek), (-7, 12, .previousWeek), (-8, 12, .previousMonth), (-30, 12, .previousMonth),
    ])
    func eachItemIsInTheGroupOfTheDayItCameIn(daysAgo: Int, hour: Int, period: InboxList.Period) {
        #expect(
            InboxList.period(
                of: item(captured: Self.today.adding(days: daysAgo), hour: hour), today: Self.today, boundary: Self.boundary, in: Self.calendar)
                == period)
    }

    /// A day more than thirty days before Tuesday 27 October 2026, and the name of its period.
    @Test(arguments: [
        (LocalDate(2026, 9, 26), "September"), (LocalDate(2026, 9, 1), "September"), (LocalDate(2026, 1, 15), "January"),
        (LocalDate(2025, 12, 31), "December 2025"), (LocalDate(2025, 10, 1), "October 2025"), (LocalDate(2025, 9, 30), "2025"),
        (LocalDate(2024, 3, 1), "2024"),
    ])
    func olderDaysAreUnderTheirMonthForAYearThenTheirYear(day: LocalDate, name: String) {
        #expect(InboxList.period(of: day, today: Self.today, in: Self.calendar).name == name)
    }

    @Test func periodsSortNewestFirst() {
        let days = [
            LocalDate(2024, 3, 1), LocalDate(2026, 9, 1), Self.today, LocalDate(2025, 12, 31), LocalDate(2026, 10, 20), LocalDate(2025, 1, 1),
        ]
        let names = Set(days.map { InboxList.period(of: $0, today: Self.today, in: Self.calendar) }).sorted().map(\.name)
        #expect(names == ["Today", "Previous 7 Days", "September", "December 2025", "2025", "2024"])
    }

    @Test(arguments: [
        (0, 9, "Cleared this morning"), (0, 14, "Cleared this afternoon"), (0, 20, "Cleared this evening"), (-1, 12, "Cleared yesterday"),
        (-6, 12, "Cleared on Wednesday"), (-15, 12, "Cleared on 12 October"),
    ])
    func whenItWasLastEmptied(daysAgo: Int, hour: Int, words: String) {
        let moment = Self.today.adding(days: daysAgo).date(in: Self.calendar, hour: hour)
        let now = Self.today.date(in: Self.calendar, hour: 21)
        #expect(InboxList.emptied(at: moment, now: now, boundary: Self.boundary, in: Self.calendar) == words)
    }

    @Test func theEmptiedLineSaysWhenOrWhatTheInboxIsFor() {
        let now = Self.today.date(in: Self.calendar, hour: 21)
        let emptied = Self.today.date(in: Self.calendar, hour: 9)
        #expect(
            InboxList.emptiedLine(at: emptied, today: Self.today, now: now, boundary: Self.boundary, in: Self.calendar) == "Cleared this morning.")
        #expect(
            InboxList.emptiedLine(at: nil, today: Self.today, now: now, boundary: Self.boundary, in: Self.calendar)
                == EmptyScreen.inbox.words(on: Self.today).line)
    }

    @Test func rowsGoUnderThePeriodOfTheRowAtTheTop() {
        let today = item(captured: Self.today)
        let older = item(captured: Self.today.adding(days: -3))
        let subtask = item(captured: Self.today)
        let rows = [ListRow(item: today), ListRow(item: older), ListRow(item: subtask, depth: 1, under: older)]
        let parts = InboxList.byPeriod(rows, today: Self.today, boundary: Self.boundary, in: Self.calendar)
        #expect(parts.map(\.period) == [.today, .previousWeek])
        #expect(parts.map { $0.rows.map(\.id) } == [[today.id], [older.id, subtask.id]])
    }
}
