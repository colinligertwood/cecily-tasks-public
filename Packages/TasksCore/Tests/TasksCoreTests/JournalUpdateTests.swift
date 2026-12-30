import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct JournalUpdateTests {
    let container: ModelContainer
    let item: Item
    let defaults: UserDefaults

    init() throws {
        container = try TasksSchema.container(at: nil)
        let context = ModelContext(container)
        try TasksSchema.seed(context)
        item = Item(title: "Kitchen refitted", list: .action)
        context.insert(item)
        try context.save()
        defaults = UserDefaults(suiteName: "journal-update-tests-\(UUID().uuidString)")!
    }

    func entries() throws -> [JournalEntry] {
        try ModelContext(container).fetch(FetchDescriptor<JournalEntry>())
    }

    @Test func nothingIsWrittenUntilItsAdded() throws {
        let update = JournalUpdate(container: container, itemID: item.id, defaults: defaults)
        update.typed("Chose the tiles.")
        NotificationCenter.default.post(name: .willSync, object: nil)
        #expect(try entries().isEmpty)
        #expect(update.hasText)
    }

    @Test func addingWritesItAtThatMomentAndStartsTheNext() throws {
        let update = JournalUpdate(container: container, itemID: item.id, defaults: defaults)
        update.typed("Chose the tiles with Sam.")
        let now = Date.now
        #expect(update.add(at: now) != nil)
        let entry = try #require(try entries().first)
        #expect(entry.kind == .written && entry.text == "Chose the tiles with Sam." && entry.at == now)
        #expect(entry.itemID == item.id && entry.itemTitle == "Kitchen refitted")
        #expect(update.current.isEmpty && !update.hasText && update.generation == 1)
    }

    @Test func anEmptyOrBlankUpdateIsntAdded() throws {
        let update = JournalUpdate(container: container, itemID: item.id, defaults: defaults)
        #expect(update.add() == nil)
        update.typed("  \n ")
        #expect(!update.hasText && update.add() == nil)
        #expect(try entries().isEmpty)
    }

    @Test func theDraftIsKeptForTheNextTime() throws {
        JournalUpdate(container: container, itemID: item.id, defaults: defaults).typed("Chose the tiles.")
        let again = JournalUpdate(container: container, itemID: item.id, defaults: defaults)
        #expect(again.current == "Chose the tiles." && again.hasText)
        #expect(JournalUpdate(container: container, itemID: nil, defaults: defaults).current.isEmpty, "the day's draft is its own")
        again.add()
        #expect(JournalUpdate(container: container, itemID: item.id, defaults: defaults).current.isEmpty)
    }

    @Test func anUpdateAboutTheDayHasNoItem() throws {
        let update = JournalUpdate(container: container, itemID: nil, defaults: defaults)
        update.typed("Short day, at the dentist.")
        update.add()
        let entry = try #require(try entries().first)
        #expect(entry.itemID == nil && entry.itemTitle.isEmpty)
    }

    @Test func anUpdateAboutAnItemNotYetMadeMakesIt() throws {
        let id = UUID()
        let update = JournalUpdate(container: container, itemID: id, defaults: defaults) { context in
            let made = Item(title: "Planning meeting", bucket: .reference)
            made.id = id
            context.insert(made)
            return (made, Clarifier.Undo([made], made: [made.recordID], title: made.title))
        }
        update.typed("Agreed the budget.")
        let undos = try #require(update.add())
        #expect(undos.count == 2, "the item's undo, then the entry's")
        let entry = try #require(try entries().first)
        #expect(entry.itemID == id && entry.itemTitle == "Planning meeting")
        update.typed("And the dates.")
        #expect(update.add()?.count == 1, "the item is made only once")
    }
}

@MainActor
struct AddingUndoTests {
    @Test func addingAnUpdateIsUndoneByDeletingItAndRedoneByMakingItAgain() throws {
        let container = try TasksSchema.container(at: nil)
        let context = ModelContext(container)
        try TasksSchema.seed(context)
        let defaults = UserDefaults(suiteName: "adding-undo-tests-\(UUID().uuidString)")!
        let update = JournalUpdate(container: container, itemID: nil, defaults: defaults)
        update.typed("Short day, at the dentist.")
        let undo = try #require(update.add()?.last)
        let id = try #require(try context.fetch(FetchDescriptor<JournalEntry>()).first?.id)
        let redo = try #require(undo.current(in: context))
        #expect(Clarifier.undo(undo, in: context))
        try context.save()
        #expect(try context.fetch(FetchDescriptor<JournalEntry>()).isEmpty)
        #expect(Clarifier.undo(redo, in: context))
        try context.save()
        let back = try #require(try context.fetch(FetchDescriptor<JournalEntry>()).first)
        #expect(back.id == id && back.text == "Short day, at the dentist.")
    }
}

@MainActor
struct EditingEntriesTests {
    let container: ModelContainer
    let context: ModelContext
    let entry: JournalEntry

    init() throws {
        container = try TasksSchema.container(at: nil)
        context = ModelContext(container)
        try TasksSchema.seed(context)
        let item = Item(title: "Kitchen refitted", list: .action)
        context.insert(item)
        entry = Journal.write("Chose the tiles.", about: item, in: context, boundary: DayBoundary(), calendar: .current)
        try context.save()
    }

    func texts() throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<JournalEntry>()).map(\.text)
    }

    @Test func anEditIsSavedAMomentAfterTypingStops() async throws {
        let draft = EntryDraft(container: container, entry: entry, saveDelay: .milliseconds(10))
        draft.typed("Chose the tiles with Sam.")
        for _ in 0..<100 where try texts() != ["Chose the tiles with Sam."] {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try texts() == ["Chose the tiles with Sam."])
    }

    @Test func anEditIsSavedBeforeSync() throws {
        let draft = EntryDraft(container: container, entry: entry)
        draft.typed("Chose the tiles with Sam.")
        NotificationCenter.default.post(name: .willSync, object: nil)
        #expect(try texts() == ["Chose the tiles with Sam."])
    }

    @Test func anEntryEditedChangesItself() throws {
        let draft = EntryDraft(container: container, entry: entry)
        #expect(draft.current == "Chose the tiles.")
        draft.typed("Chose the tiles with Sam.")
        let undo = try #require(draft.finish())
        #expect(try texts() == ["Chose the tiles with Sam."])
        #expect(Clarifier.undo(undo, in: context))
        try context.save()
        #expect(try texts() == ["Chose the tiles."])
    }

    @Test func anEntryFinishedAsItWasOpenedHasNothingToUndo() {
        let draft = EntryDraft(container: container, entry: entry)
        draft.typed("Chose the tiles with Sam.")
        draft.typed("Chose the tiles.")
        #expect(draft.finish() == nil)
    }

    @Test func cancellingPutsBackTheTextItWasOpenedWith() throws {
        let draft = EntryDraft(container: container, entry: entry)
        draft.typed("Chose the tiles with Sam.")
        draft.save()
        #expect(try texts() == ["Chose the tiles with Sam."])
        draft.cancel()
        #expect(try texts() == ["Chose the tiles."])
    }

    @Test func anEntryFinishedEmptyIsDeletedAndMadeAgainByItsUndo() throws {
        let draft = EntryDraft(container: container, entry: entry)
        draft.typed("")
        let undo = try #require(draft.finish())
        #expect(try texts().isEmpty && draft.entryID == nil)
        #expect(Clarifier.undo(undo, in: context))
        try context.save()
        #expect(try texts() == ["Chose the tiles."])
    }

    @Test func anEntryEmptiedWhileItsEditedKeepsItsTextUntilItsFinished() throws {
        let draft = EntryDraft(container: container, entry: entry)
        draft.typed("")
        draft.save()
        NotificationCenter.default.post(name: .willSync, object: nil)
        #expect(try texts() == ["Chose the tiles."])
        draft.typed("Chose the floor tiles.")
        draft.finish()
        #expect(try texts() == ["Chose the floor tiles."])
    }

    @Test func aDeletedEntryIsMadeAgainByUndoAndDeletedAgainByRedo() throws {
        let id = entry.id
        let undo = Journal.delete(entry, in: context)
        try context.save()
        #expect(try texts().isEmpty)
        let redo = try #require(undo.current(in: context))
        #expect(Clarifier.undo(undo, in: context))
        try context.save()
        let made = try #require(try context.fetch(FetchDescriptor<JournalEntry>()).first)
        #expect(made.id == id && made.text == "Chose the tiles." && made.itemTitle == "Kitchen refitted")
        #expect(Clarifier.undo(redo, in: context))
        try context.save()
        #expect(try texts().isEmpty)
    }
}
