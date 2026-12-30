import Foundation
import Observation
import SwiftData
import Testing

@testable import TasksCore

/// Notes are Markdown, saved as they're typed.
@MainActor
struct NoteDraftTests {
    let container: ModelContainer
    let itemID: UUID

    init() throws {
        container = try TasksSchema.container(at: nil)
        let context = ModelContext(container)
        let item = Item(title: "Call the insurer")
        context.insert(item)
        try context.save()
        itemID = item.id
    }

    func saved() throws -> Item? {
        let id = itemID
        return try ModelContext(container).fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    @Test func notesTypedAndLeftAreThereWhenTheyOpenAgain() throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        draft.text = "**Policy** 1234"
        draft.save()
        let reopened = NoteDraft(container: container, itemID: itemID)
        #expect(reopened.text == "**Policy** 1234")
        #expect(try saved()?.body == "**Policy** 1234" && saved()?.title == "Call the insurer")
    }

    @Test func typingIsSavedSoonAfterItStops() async throws {
        let wait = Duration.milliseconds(50)
        let draft = NoteDraft(container: container, itemID: itemID, saveDelay: wait)
        draft.text = "Ask about the excess"
        #expect(try saved()?.body == "")
        for _ in 0..<100 where try saved()?.body != "Ask about the excess" {
            try await Task.sleep(for: .milliseconds(20))
        }
        extendLifetime(draft)
        #expect(try saved()?.body == "Ask about the excess")
    }

    @Test func syncingSavesWhatsBeingTypedFirst() throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        draft.text = "Typed just before Sync Now"
        NotificationCenter.default.post(name: .willSync, object: nil)
        #expect(try saved()?.body == "Typed just before Sync Now")
    }

    @Test func typingChangesNothingViewsWatchAndIsSaved() throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        let changed = Flag()
        withObservationTracking {
            _ = draft.current
        } onChange: {
            changed.isSet = true
        }
        draft.typed("Typed in the editor")
        #expect(!changed.isSet)
        #expect(draft.current == "Typed in the editor")
        draft.save()
        #expect(try saved()?.body == "Typed in the editor")
    }

    /// Typing comes in from the editor (`typed(_:)`) or is set as `text`.
    @Test(arguments: [true, false])
    func aChangeFromSyncShowsUnlessTypingIsUnsaved(inTheEditor: Bool) throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        func type(_ text: String) {
            if inTheEditor { draft.typed(text) } else { draft.text = text }
        }
        let context = ModelContext(container)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        item.body = "**from** the iPhone"
        try context.save()
        draft.reload()
        #expect(draft.text == "**from** the iPhone" && draft.current == "**from** the iPhone")
        type("typed and saved")
        draft.save()
        item.body = "changed on another Mac"
        try context.save()
        draft.reload()
        #expect(draft.text == "changed on another Mac" && draft.current == "changed on another Mac")
        type("typing here")
        item.body = "changed again"
        try context.save()
        draft.reload()
        #expect(draft.current == "typing here")
    }

    @Test func aSaveElsewhereIsReadAgain() async throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        let context = ModelContext(container)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        item.body = "changed on another Mac"
        try context.save()
        for _ in 0..<100 where draft.text != "changed on another Mac" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(draft.text == "changed on another Mac" && draft.current == "changed on another Mac")
    }

    @Test func typingSavedOverAChangeElsewhereKeepsTheOtherVersion() throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        draft.typed("typed here")
        let context = ModelContext(container)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        item.body = "changed on another Mac"
        try context.save()
        draft.save()
        #expect(try saved()?.body == "typed here")
        let copies = try ModelContext(container).fetch(FetchDescriptor<ConflictedCopy>())
        #expect(copies.map(\.text) == ["changed on another Mac"])
        #expect(copies.first?.recordName == itemID.uuidString && copies.first?.field == "body")
    }

    @Test func savingOnlyWhatsTypedHereKeepsNoCopy() throws {
        let draft = NoteDraft(container: container, itemID: itemID)
        draft.typed("first")
        draft.save()
        draft.typed("second")
        draft.save()
        #expect(try saved()?.body == "second")
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ConflictedCopy>()) == 0)
    }
}

/// An event's notes, which make the note in Reference linked to it the first time there's
/// something to save.
@MainActor
struct EventNoteDraftTests {
    let container: ModelContainer
    let event = CalendarEvent(
        id: "noor-0", title: "1:1 with Noor", start: .now, end: .now.addingTimeInterval(1800), isAllDay: false, calendarID: "work",
        reach: .always, seriesID: "noor", isRecurring: true, in: .current)

    init() throws {
        container = try TasksSchema.container(at: nil)
    }

    func draft() -> NoteDraft {
        NoteDraft(container: container) { [event] context in AgendaEvents.newMeetingNote(for: event, in: context).note }
    }

    func items() throws -> [Item] {
        try ModelContext(container).fetch(FetchDescriptor<Item>())
    }

    @Test func theFirstSaveMakesTheEventsNoteAndLaterSavesWriteToIt() throws {
        let draft = draft()
        #expect(draft.itemID == nil)
        draft.text = "Ask about the offsite"
        draft.save()
        let note = try #require(try items().first)
        #expect(try items().count == 1 && note.body == "Ask about the offsite" && draft.itemID == note.id)
        draft.text = "Ask about the offsite and the budget"
        draft.save()
        #expect(try items().map(\.body) == ["Ask about the offsite and the budget"])
    }

    @Test func notesTypedForANoteLinkedMeanwhileKeepItsNotesAsAConflictedCopy() throws {
        let context = ModelContext(container)
        let linked = AgendaEvents.newMeetingNote(for: event, in: context).note
        linked.body = "Agenda"
        try context.save()
        let draft = NoteDraft(container: container) { [event] context in AgendaEvents.note(for: event, in: context).note }
        draft.text = "Ask about the offsite"
        draft.save()
        #expect(try items().map(\.body) == ["Ask about the offsite"] && draft.itemID == linked.id)
        let copies = try ModelContext(container).fetch(FetchDescriptor<ConflictedCopy>())
        #expect(copies.map(\.text) == ["Agenda"])
    }

    @Test func nothingTypedMakesNothing() throws {
        let draft = draft()
        draft.text = "a"
        draft.text = ""
        draft.save()
        NotificationCenter.default.post(name: .willSync, object: nil)
        #expect(try items().isEmpty && draft.itemID == nil)
    }
}

/// Whether something happened, set from a closure that may run on another thread.
private final class Flag: @unchecked Sendable {
    var isSet = false
}
