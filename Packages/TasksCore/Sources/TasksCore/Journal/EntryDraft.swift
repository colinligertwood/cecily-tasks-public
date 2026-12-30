import Foundation
import OSLog
import Observation
import SwiftData

/// A written journal entry being edited: saved a moment after typing stops (two seconds unless
/// it's given another wait), before sync runs, and when it's finished. While it's empty its text
/// is left as it was, and an entry finished empty is deleted. Cancelling puts back the text it was
/// opened with. What the editor types comes in through `typed(_:)`, which nothing watches, so a
/// keystroke changes nothing views see.
@MainActor
@Observable
public final class EntryDraft {
    /// The entry being edited, until it's emptied.
    public private(set) var entryID: UUID?
    /// Why the last save failed, if it did.
    public private(set) var problem: String?

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private var typedText = ""
    /// The text it was opened with.
    @ObservationIgnored private let opened: String
    /// The entry as it was opened, to put back when the edit is undone.
    @ObservationIgnored private let before: Clarifier.Undo
    @ObservationIgnored private var hasUnsaved = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var observer: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "editing")

    /// A written entry, to be edited.
    public init(container: ModelContainer, entry: JournalEntry, saveDelay: Duration = .seconds(2)) {
        self.container = container
        self.saveDelay = saveDelay
        entryID = entry.id
        typedText = entry.text
        opened = entry.text
        before = Clarifier.Undo([entry], title: entry.itemTitle)
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// What's been typed.
    public var current: String { typedText }

    /// Takes what's been typed in the editor, to save once typing stops.
    public func typed(_ value: String) {
        guard value != typedText else { return }
        typedText = value
        hasUnsaved = true
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .willSync, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.save() }
            }
        }
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Saves now, if anything's changed since the last save and it isn't empty.
    public func save() {
        saveTask?.cancel()
        guard hasUnsaved, !isEmpty else { return }
        change { entry, _ in
            entry.text = typedText
            entry.modifiedAt = .now
        }
    }

    /// Saves the entry, or deletes it when it's empty. The undo of that: putting back the entry
    /// as it was opened, or making it again when it's deleted; nil when it's as it was opened.
    @discardableResult
    public func finish() -> Clarifier.Undo? {
        guard isEmpty else {
            save()
            return typedText == opened || problem != nil ? nil : before
        }
        saveTask?.cancel()
        var undo: Clarifier.Undo?
        change { entry, context in undo = Journal.delete(entry, in: context) }
        if undo != nil { entryID = nil }
        return undo
    }

    /// Puts back the text it was opened with.
    public func cancel() {
        saveTask?.cancel()
        typedText = opened
        hasUnsaved = true
        change { entry, _ in
            guard entry.text != opened else { return }
            entry.text = opened
            entry.modifiedAt = .now
        }
    }

    private var isEmpty: Bool { typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Makes `edit` to the entry, in a context of its own, and saves it.
    private func change(_ edit: (JournalEntry, ModelContext) -> Void) {
        guard let entryID else { return }
        let context = ModelContext(container)
        do {
            guard let entry = try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == entryID })).first else { return }
            edit(entry, context)
            if context.hasChanges { try context.save() }
            hasUnsaved = false
            problem = nil
        } catch {
            log.error("Couldn't save a journal entry: \(error.localizedDescription, privacy: .public)")
            problem = "Couldn't save this entry. \(error.localizedDescription)"
        }
    }
}
