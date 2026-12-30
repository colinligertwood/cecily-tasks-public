import Foundation
import Testing

@testable import TasksCore

/// Runs of days: which days they are, how they step, and what they're called.
struct DayRunTests {
    /// A Wednesday.
    static let today = LocalDate(2026, 12, 30)

    @Test func theDaysAreInOrderWhicheverComesFirst() {
        let (a, b) = (LocalDate(2027, 1, 12), LocalDate(2027, 1, 14))
        #expect(DayRun(from: b, to: a) == DayRun(from: a, to: b))
        #expect(DayRun(from: b, to: a).count == 3 && !DayRun(from: a, to: b).isOneDay)
        #expect(DayRun(a).count == 1 && DayRun(a).isOneDay)
        #expect([11, 12, 14, 15].map { DayRun(from: a, to: b).contains(LocalDate(2027, 1, $0)) } == [false, true, true, false])
    }

    @Test func onlyTheRunsNothingElseHasAreNeeded() {
        let standing = DayRun(from: LocalDate(2026, 11, 1), to: LocalDate(2027, 12, 31))
        let may = DayRun(from: LocalDate(2028, 4, 30), to: LocalDate(2028, 6, 10))
        let picked = DayRun(LocalDate(2028, 5, 9))
        let across = DayRun(from: LocalDate(2028, 6, 8), to: LocalDate(2028, 6, 14))
        let edge = DayRun(from: LocalDate(2027, 12, 26), to: LocalDate(2028, 2, 5))
        #expect(DayRun.needed([DayRun(Self.today), standing], besides: standing).isEmpty)
        #expect(DayRun.needed([picked, may, may], besides: standing) == [may])
        #expect(DayRun.needed([across, may], besides: standing) == [may, across], "partly in another")
        #expect(DayRun.needed([may, edge], besides: standing) == [edge, may], "partly in the standing days")
    }

    /// A day, the day weeks start on, and the week's first day.
    @Test(arguments: [
        (LocalDate(2026, 12, 30), 2, LocalDate(2026, 12, 28)), (LocalDate(2026, 12, 30), 1, LocalDate(2026, 12, 27)),
        (LocalDate(2026, 12, 28), 2, LocalDate(2026, 12, 28)), (LocalDate(2027, 1, 3), 2, LocalDate(2026, 12, 28)),
        (LocalDate(2027, 1, 3), 1, LocalDate(2027, 1, 3)), (LocalDate(2027, 1, 2), 7, LocalDate(2027, 1, 2)),
    ])
    func aWeekIsSevenDaysFromItsFirst(day: LocalDate, weekStart: Int, first: LocalDate) {
        let week = DayRun.week(of: day, weekStart: weekStart)
        #expect(week == DayRun(from: first, to: first.adding(days: 6)))
        #expect(week.contains(day))
    }

    @Test(arguments: [(LocalDate(2027, 2, 10), 28), (LocalDate(2028, 2, 29), 29), (LocalDate(2026, 12, 31), 31)])
    func aMonthIsAllItsDays(day: LocalDate, count: Int) {
        let month = DayRun.month(of: day)
        #expect(month.first == LocalDate(day.year, day.month, 1) && month.count == count)
    }

    @Test func steppingMovesByItsOwnLength() {
        #expect(DayRun(Self.today).stepped(by: 2) == DayRun(LocalDate(2027, 1, 1)))
        let three = DayRun(from: LocalDate(2027, 1, 12), to: LocalDate(2027, 1, 14))
        #expect(three.stepped(by: 1) == DayRun(from: LocalDate(2027, 1, 15), to: LocalDate(2027, 1, 17)))
        #expect(three.stepped(by: 1).stepped(by: -1) == three)
    }

    @Test func aRunIsNamedByItsDaysWithTheYearWhenItsAnother() {
        let day = { (day: LocalDate) in day.date(in: .current, hour: 12) }
        let named = Date.FormatStyle().weekday(.wide).day().month(.wide)
        #expect(DayRun(Self.today).name(today: Self.today) == day(Self.today).formatted(named))
        let next = LocalDate(2027, 1, 12)
        #expect(DayRun(next).name(today: Self.today) == day(next).formatted(named.year()))
        let run = DayRun(from: LocalDate(2026, 12, 7), to: LocalDate(2026, 12, 9))
        #expect(!run.name(today: Self.today).contains("2026"))
        #expect(DayRun.week(of: Self.today, weekStart: 2).name(today: Self.today).contains("2027"))
    }

    /// Runs, and the title each has on a Wednesday when there's nothing to do then, with weeks
    /// starting on Monday.
    static let empty: [(DayRun, String)] = [
        (DayRun(today), "Wide open"), (DayRun(LocalDate(2026, 12, 31)), "Tomorrow, wide open"),
        (DayRun(LocalDate(2027, 1, 20)), "The day, wide open"), (DayRun(LocalDate(2026, 12, 29)), "Already happened"),
        (DayRun(from: LocalDate(2026, 12, 1), to: LocalDate(2026, 12, 29)), "Already happened"),
        (.week(of: today, weekStart: 2), "This week, wide open"), (.week(of: LocalDate(2027, 1, 5), weekStart: 2), "Next week, wide open"),
        (.month(of: today), "December, wide open"), (DayRun(from: today, to: LocalDate(2027, 1, 2)), "The way, wide open"),
    ]

    @Test(arguments: empty)
    func anEmptyRunSaysWhatItIs(run: DayRun, title: String) {
        #expect(run.empty(today: Self.today, weekStart: 2).title == title)
    }

    @Test(arguments: [
        (DayRun(today), "Nothing yet today"), (DayRun(LocalDate(2026, 12, 29)), "Nothing on this day"),
        (DayRun(from: LocalDate(2026, 12, 28), to: LocalDate(2026, 12, 29)), "Nothing on these days"),
        (.week(of: today, weekStart: 2), "Nothing yet"), (DayRun(LocalDate(2026, 12, 31)), "Nothing yet"),
    ])
    func anEmptyJournalSaysWhatItIs(run: DayRun, title: String) {
        #expect(run.emptyJournal(today: Self.today).title == title)
        #expect((run.emptyJournal(today: Self.today) == .notYet) == (run.first > Self.today))
    }
}
