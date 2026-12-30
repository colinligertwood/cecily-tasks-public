import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct BoardAgeTests {
    let today = OverviewTests.today
    let calendar = OverviewTests.calendar
    let boundary = DayBoundary()

    /// A record of `item` on the day `daysAgo` days before today, in `list`, with `changes`.
    func record(_ item: Item, daysAgo: Int, in list: Bucket, _ changes: [ItemDay.Change]) -> ItemDay {
        let record = ItemDay()
        record.itemID = item.id
        record.localDay = today.adding(days: -daysAgo)
        record.list = list
        record.changes = changes
        return record
    }

    func since(_ item: Item, in column: OverviewColumn, _ history: [ItemDay]) -> LocalDate? {
        BoardAge.since(item, in: column, history: history, boundary: boundary, calendar: calendar)
    }

    @Test func anInboxItemIsAsOldAsTheDayItCameBackOrElseWasCaptured() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = context.insertItem("Insurance letter", .inbox)
        item.createdAt = today.adding(days: -9).date(in: calendar, hour: 10)
        #expect(since(item, in: .inbox, []) == today.adding(days: -9))
        let history = [
            record(item, daysAgo: 9, in: .inbox, [.made]), record(item, daysAgo: 6, in: .action, [.list]),
            record(item, daysAgo: 2, in: .inbox, [.list]), record(item, daysAgo: 1, in: .inbox, [.title]),
        ]
        #expect(since(item, in: .inbox, history) == today.adding(days: -2), "an edit there isn't an arrival")
    }

    @Test func aWaitingItemIsAsOldAsTheDayItStartedWaitingAndUnknownBefore() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = context.insertItem("Quote for the fence", .action)
        #expect(since(item, in: .waiting, []) == nil)
        #expect(since(item, in: .waiting, [record(item, daysAgo: 6, in: .waiting, [.waitingFor])]) == today.adding(days: -6))
        #expect(since(item, in: .actions, [record(item, daysAgo: 6, in: .waiting, [.waitingFor])]) == nil)
        #expect(since(item, in: .today, [record(item, daysAgo: 3, in: .action, [.made])]) == nil)
    }

    @Test func historyIsFetchedForTheItemsAskedAboutOnly() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let letter = context.insertItem("Insurance letter", .inbox)
        let fence = context.insertItem("Quote for the fence", .action)
        for record in [record(letter, daysAgo: 2, in: .inbox, [.made]), record(fence, daysAgo: 1, in: .waiting, [.waitingFor])] {
            context.insert(record)
        }
        try context.save()
        let history = BoardAge.history(of: [letter.id], in: context)
        #expect(history.keys.map { $0 } == [letter.id] && history[letter.id]?.count == 1)
        #expect(BoardAge.history(of: [], in: context).isEmpty)
    }

    @Test(arguments: [(0, String?.none), (1, "1 day"), (5, "5 days"), (13, "13 days"), (14, "2 weeks"), (62, "8 weeks"), (63, "2 months")])
    func anAgeIsSaidInDaysThenWeeksThenMonths(_ days: Int, _ words: String?) {
        #expect(BoardAge.words(days: days) == words)
    }
}
