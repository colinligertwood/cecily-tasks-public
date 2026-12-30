import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct SearchIndexTests {
    let context: ModelContext
    let index: SearchIndex

    init() throws {
        context = try ModelContext.inMemory(seeded: true)
        index = try SearchIndex(at: nil)
    }

    func refresh() throws {
        try context.save()
        try index.refresh(from: context.container)
    }

    @Test func itFindsNothingUntilItsWorkedOut() throws {
        _ = context.insertItem("Bleed the radiators", .action)
        try context.save()
        #expect(!index.isReady && index.items(withWords: "bleed", in: .own) == nil)
        try index.refresh(from: context.container)
        #expect(index.isReady && index.items(withWords: "bleed", in: .own)?.count == 1)
        #expect(index.items(withWords: "   ", in: .own) == nil)
    }

    @Test func itFindsTheStartsOfWordsInTitlesNotesAndAttachmentsWithoutCaseOrAccents() throws {
        let boiler = context.insertItem("Service the boiler", .action)
        boiler.body = "Ask about the **Café** [warranty](https://example.com/warranty)"
        let manual = context.insertItem("Manual", .reference)
        let attachment = TasksCore.Attachment(filename: "Receipt-June.pdf")
        context.insert(attachment)
        attachment.item = manual
        try refresh()
        #expect(index.items(withWords: "serv boil", in: .own) == [boiler.id])
        #expect(index.items(withWords: "cafe", in: .own) == [boiler.id])
        #expect(index.items(withWords: "warr", in: .own) == [boiler.id])
        #expect(index.items(withWords: "example", in: .own) == [], "not a link's address")
        #expect(index.items(withWords: "receipt", in: .own) == [manual.id])
        #expect(index.items(withWords: "boiler manual", in: .own) == [], "every word, in one item")
    }

    @Test func peopleAndTheJournalAreForSearchAlone() throws {
        let quote = context.insertItem("Roof quote", .action)
        quote.promisedTo = ["Priya"]
        quote.waitingOn = "Sam"
        _ = Journal.write("Chose the slate tiles", about: quote, in: context, at: .now, boundary: DayBoundary(), calendar: .current)
        try refresh()
        #expect(index.items(withWords: "priya", in: .own) == [])
        #expect(index.items(withWords: "priya sam", in: .everything) == [quote.id])
        #expect(index.items(withWords: "roof slate", in: .everything) == [quote.id])
        #expect(index.journal(withWords: "slate")?.entries.count == 1)
        #expect(index.journal(withWords: "roof slate")?.entries.count == 1, "with its item's title")
    }

    @Test func itKeepsUpWithChangesAndDeletions() throws {
        let item = context.insertItem("Paint the fence", .action)
        try refresh()
        item.setTitle("Stain the fence", at: .now.addingTimeInterval(1))
        try refresh()
        #expect(index.items(withWords: "paint", in: .own) == [])
        #expect(index.items(withWords: "stain", in: .own) == [item.id])
        context.delete(item)
        try refresh()
        #expect(index.items(withWords: "fence", in: .own) == [])
    }

    @Test func aFileIndexIsKeptAndOneThatCantBeReadIsMadeAgain() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Search.sqlite")
        let item = context.insertItem("Renew the passport", .action)
        try context.save()
        try SearchIndex(at: url).refresh(from: context.container)
        let reopened = try SearchIndex(at: url)
        try reopened.refresh(from: context.container)
        #expect(reopened.items(withWords: "passport", in: .own) == [item.id])
        try Data("not a database".utf8).write(to: url)
        let remade = try SearchIndex(at: url)
        try remade.refresh(from: context.container)
        #expect(remade.items(withWords: "passport", in: .own) == [item.id])
    }

    @Test func theListsAndSearchTakeWhatTheIndexFound() throws {
        let note = context.insertItem("Boiler manual", .reference)
        let task = context.insertItem("Service the boiler", .action)
        try refresh()
        let own = try #require(index.items(withWords: "boiler", in: .own))
        #expect(ItemSearch.matches(note, words: "boiler", indexed: own))
        var filter = ActionsFilter(words: "boiler")
        filter.indexed = [note.id]
        #expect(!filter.admits(task, today: LocalDate(2026, 11, 15)), "only what the index found")
        let everything = try #require(index.excerpts(withWords: "service"))
        #expect(ItemSearch.results([note, task], query: "service", indexed: everything).flatMap(\.results).map(\.item.id) == [task.id])
        task.body = "Call before the end of the month for the annual check"
        task.setTitle("Boiler", at: .now.addingTimeInterval(1))
        try refresh()
        let annual = try #require(index.excerpts(withWords: "annual"))
        let found = ItemSearch.results([note, task], query: "annual", indexed: annual).flatMap(\.results)
        #expect(found.map(\.item.id) == [task.id] && found.first?.excerpt?.contains("annual") == true)
    }
}
