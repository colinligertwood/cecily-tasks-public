import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct JournalSearchAndExportTests {
    let context: ModelContext
    let kitchen: Item
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    init() throws {
        context = try ModelContext.inMemory(seeded: true)
        kitchen = context.insertItem("Kitchen refitted", .action)
        kitchen.body = "Quotes from two contractors."
        try context.save()
    }

    func write(_ text: String, about item: Item?, on day: LocalDate, hour: Int = 9) {
        let entry = Journal.write(
            text, about: item, in: context, at: day.date(in: Self.calendar, hour: hour), boundary: DayBoundary(), calendar: Self.calendar)
        entry.localDay = day
    }

    @Test func anItemIsFoundByWhatsWrittenInItsJournal() throws {
        write("Chose the **oak** worktops with Sam.", about: kitchen, on: LocalDate(2026, 11, 11))
        try context.save()
        let journals = ItemSearch.journals(in: context)
        let found = ItemSearch.results([kitchen], query: "oak worktop", journals: journals).flatMap(\.results)
        #expect(found.map(\.item.id) == [kitchen.id])
        #expect(found.first?.excerpt == "Chose the oak worktops with Sam.")
        #expect(ItemSearch.results([kitchen], query: "oak").isEmpty, "not without its journal")
    }

    @Test func theJournalsFilterFindsLinesWithEveryWordOnEveryDayNewestFirst() throws {
        write("Chose the oak worktops with Sam.", about: kitchen, on: LocalDate(2026, 11, 11))
        write("Booked the plumber.", about: kitchen, on: LocalDate(2026, 11, 12))
        write("Oak floor samples arrived.", about: nil, on: LocalDate(2026, 11, 13))
        try context.save()
        let found = try Journal.matching("oak", in: context)
        #expect(found.map(\.day) == [LocalDate(2026, 11, 13), LocalDate(2026, 11, 11)])
        #expect(found.allSatisfy { $0.lines.count == 1 })
        #expect(try Journal.matching("oak worktops", in: context).map(\.day) == [LocalDate(2026, 11, 11)])
        #expect(try Journal.matching("kitchen", in: context).map(\.day) == [LocalDate(2026, 11, 12), LocalDate(2026, 11, 11)], "by its item's title")
        #expect(try Journal.matching("  ", in: context).isEmpty)
        let rows = JournalRow.rows(of: try Journal.matching("oak", in: context))
        #expect(rows.first?.content == .day(LocalDate(2026, 11, 13)) && rows.last?.hasRoomBelow == true)
    }

    @Test func wordsInTheNotesAreExcerptedBeforeTheJournals() throws {
        write("Two quotes in.", about: kitchen, on: LocalDate(2026, 11, 11))
        try context.save()
        let found = ItemSearch.results([kitchen], query: "quotes", journals: ItemSearch.journals(in: context)).flatMap(\.results)
        #expect(found.first?.excerpt == "Quotes from two contractors.")
    }

    @Test func theDaysOwnEntriesArentAnItems() throws {
        write("Short day, at the dentist.", about: nil, on: LocalDate(2026, 11, 11))
        try context.save()
        #expect(ItemSearch.journals(in: context).isEmpty)
    }

    @Test func anItemsMarkdownHasItsJournalOldestFirst() throws {
        write("Measured the kitchen.", about: kitchen, on: LocalDate(2026, 10, 15))
        write("Chose the **oak** worktops.", about: kitchen, on: LocalDate(2026, 11, 11), hour: 14)
        try context.save()
        let markdown = MarkdownExport.markdown(for: kitchen, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        let journal = try #require(markdown.range(of: "## Journal").map { String(markdown[$0.lowerBound...]) })
        #expect(markdown.hasPrefix("# Kitchen refitted"))
        #expect(
            journal
                == """
                ## Journal

                ### Thursday, October 15, 2026

                **9:00\u{202F}AM** Measured the kitchen.

                ### Wednesday, November 11, 2026

                **2:00\u{202F}PM** Chose the **oak** worktops.
                """)
    }

    @Test func anItemWithNothingInItsJournalHasNoJournal() {
        #expect(!MarkdownExport.markdown(for: kitchen).contains("## Journal"))
    }
}
