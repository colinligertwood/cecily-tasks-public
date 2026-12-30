import AppKit
import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// The journal entry with `id`, while it's in the store.
    func journalEntry(_ id: UUID) -> JournalEntry? {
        try? context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == id })).first
    }

    /// The update being written about the item with `itemID`, or about the day with nil: one for
    /// each, shared by every field writing it, so an update added in one is gone from the others.
    /// With `making`, the item is made as the update is added, when there's none yet.
    func journalUpdate(for itemID: UUID?, making: JournalUpdate.Making? = nil) -> JournalUpdate {
        if let update = journalUpdates[itemID] {
            if let making { update.making = making }
            return update
        }
        let update = JournalUpdate(container: container, itemID: itemID, making: making)
        journalUpdates[itemID] = update
        return update
    }

    /// The update being written in an event's journal: the one about the note linked to its
    /// series, or with none linked, one that makes the note as it's added, as the event's notes do.
    func journalUpdate(for event: CalendarEvent) -> JournalUpdate {
        let notes = (try? context.fetch(FetchDescriptor<Item>(predicate: ReferenceList.openNotes))) ?? []
        let note = AgendaEvents.linkedNote(for: event, in: notes)
        let making: JournalUpdate.Making = { context in
            let found = AgendaEvents.note(for: event, in: context)
            return (found.note, found.undo)
        }
        return journalUpdate(for: note?.id ?? AgendaEvents.noteID(for: event.seriesID), making: note == nil ? making : nil)
    }

    /// Starts `update` in quick entry, about what `about` names.
    func write(_ update: JournalUpdate, about: String) {
        QuickEntryPanel.shared.write(update, about: about)
    }

    /// Starts an update in quick entry for New Journal Entry: about the one item the Item menu
    /// acts on, unless it's in the Trash; or with no item, the event open in front, when its
    /// calendar identifies it, or the item the entry open in front is about; or else the day.
    func writeUpdate() {
        let items = commandItems
        if items.count == 1, let item = items.first, !item.isTrashed {
            write(journalUpdate(for: item.id), about: item.displayTitle)
        } else if items.isEmpty, let event = openEvent, !event.seriesID.isEmpty {
            write(journalUpdate(for: event), about: event.displayTitle)
        } else if items.isEmpty, let item = openEntryItem {
            write(journalUpdate(for: item.id), about: item.displayTitle)
        } else {
            write(journalUpdate(for: nil), about: dayUpdateName)
        }
    }

    /// The item the written entry open in front is about, while it's in the store and not in the
    /// Trash.
    private var openEntryItem: Item? {
        guard let entryID = activeWindow.entry, let id = journalEntry(entryID)?.itemID else { return nil }
        let item = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
        return item.flatMap { $0.isTrashed ? nil : $0 }
    }

    /// Opens the written entry with `id` in a window of its own, to edit.
    func editEntry(_ id: UUID) {
        JournalEntryWindows.open(id, model: self)
    }

    /// Deletes the entry the window in front edits, and closes the window, as one step that can
    /// be undone.
    func deleteOpenEntry() {
        guard let id = activeWindow.entry else { return }
        NSApp.keyWindow?.close()
        deleteEntries([id])
    }

    /// What an update about the day is said to be about: "Today, Saturday, November 14".
    var dayUpdateName: String {
        "Today, " + JournalWords(year: today.year, calendar: .current).said(today)
    }

    /// What's been written in each item's journal, by the item's ID, newest first, for search.
    var writtenJournals: [UUID: [String]] {
        let journals = journalTexts ?? WrittenJournals(context: context)
        journalTexts = journals
        return journals.texts
    }

    /// The nearest days before and after `day` with something in the journal, the one after it
    /// today when nothing comes before then, and nil after today. Before a day that hasn't come is
    /// today.
    func journalDays(around day: LocalDate) -> (before: LocalDate?, after: LocalDate?) {
        guard day <= today else { return (today, nil) }
        let before = Journal.day(before: day, in: context)
        guard day < today else { return (before, nil) }
        return (before, min(Journal.day(after: day, in: context) ?? today, today))
    }

    /// Opens what a link in a journal goes to: an item that can be opened, or else, for one
    /// deleted or in the Trash, its journal on the Journal page.
    func openFromJournal(_ link: NoteLink) {
        guard case .item(let id) = link else { return open(link) }
        let item = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
        if let item, !item.isTrashed { return open(link) }
        go(to: .journal)
        journalItem = id
    }

    /// Adds `update` to its journal, as a step that can be undone. Whether it was added.
    @discardableResult
    func add(_ update: JournalUpdate) -> Bool {
        guard let undos = update.add() else { return false }
        register(undos, named: "Add Journal Entry")
        return true
    }

    /// Deletes the written journal entries with `ids`, as one step that can be undone.
    /// Finishes editing an entry: saves it, or deletes it when it's been emptied, as a step that
    /// can be undone, with `undoManager`, or else the window in front's.
    func finish(_ draft: EntryDraft, undoManager: UndoManager? = nil) {
        guard let undo = draft.finish() else { return }
        let name = draft.entryID == nil ? "Delete Entry" : "Edit Entry"
        guard let manager = undoManager else { return register([undo], named: name) }
        UndoSteps.register([undo], named: name, in: context, with: manager) { [weak self] in self?.save() }
    }

    func deleteEntries(_ ids: [UUID]) {
        let entries = ids.compactMap(journalEntry).filter { $0.kind == .written }
        guard !entries.isEmpty else { return }
        let undos = entries.map { Journal.delete($0, in: context) }
        save()
        register(undos, named: entries.count == 1 ? "Delete Entry" : "Delete Entries")
    }
}

/// What's been written in each item's journal, worked out when it's first asked for after an
/// entry is written, changed or deleted.
@MainActor
final class WrittenJournals {
    private let context: ModelContext
    private let observer: ResultsObserver<JournalEntry, Never>?
    private var worked: [UUID: [String]]?

    init(context: ModelContext) {
        self.context = context
        let written = JournalEntry.Kind.written.rawValue
        observer = try? ResultsObserver(filterBy: #Predicate<JournalEntry> { $0.kindRaw == written }, sortBy: [], modelContext: context)
    }

    /// By the item's ID, newest first.
    var texts: [UUID: [String]] {
        if let worked { return worked }
        let texts = withObservationTracking {
            _ = observer?.results.count
            return ItemSearch.journals(in: context)
        } onChange: { [weak self] in
            Task { @MainActor in self?.worked = nil }
        }
        worked = texts
        return texts
    }
}
