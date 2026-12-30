import Foundation
import Testing

@testable import TasksCore

/// Empty screens' words change with the day: a set for each weekday, and for Saturday and Sunday
/// in each season.
struct EmptyWordsTests {
    @Test func everyScreenHasASetForEachWeekdayAndEachSeasonsWeekend() {
        for screen in EmptyScreen.allCases {
            #expect(screen.sets.count == 13, "\(screen)")
            #expect(screen.sets.allSatisfy { !$0.title.isEmpty && !$0.line.isEmpty && !$0.title.hasSuffix(".") }, "\(screen)")
        }
    }

    /// 2 November 2026 is a Monday.
    @Test(arguments: [
        (LocalDate(2026, 11, 2), 0), (LocalDate(2026, 11, 6), 4),
        (LocalDate(2026, 12, 5), 5), (LocalDate(2026, 12, 6), 6),
        (LocalDate(2026, 4, 4), 7), (LocalDate(2026, 4, 5), 8),
        (LocalDate(2026, 7, 4), 9), (LocalDate(2026, 7, 5), 10),
        (LocalDate(2026, 11, 7), 11), (LocalDate(2026, 11, 8), 12),
    ])
    func eachDayHasItsSet(day: LocalDate, index: Int) {
        #expect(EmptyDay.index(of: day) == index)
    }

    @Test func aScreenSaysTheSameAllDayAndSomethingElseTheNext() {
        let monday = LocalDate(2026, 11, 2)
        #expect(EmptyScreen.inbox.words(on: monday) == EmptyWords("Clean start", "Won't last."))
        #expect(EmptyScreen.inbox.words(on: monday.adding(days: 1)) == EmptyWords("Inbox empty", "Steady as she goes."))
        #expect(EmptyScreen.today.words(on: LocalDate(2026, 7, 5)) == EmptyWords("Day of rest", "Nice out, probably."))
    }
}
