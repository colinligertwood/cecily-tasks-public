import Foundation
import OSLog
import Observation
import SwiftData

/// An item's notes being edited, as Markdown: saved to the store a moment after typing stops
/// (two seconds unless it's given another wait), when the editor loses the cursor, before sync
/// runs, and when the editor closes, so nothing typed is ever only on screen. The wait keeps a save, which every view built on items is worked out
/// again for, from landing in a short pause in typing.
/// Notes changed in the store meanwhile, by sync, another window or an undo, are read again
/// unless there's typing not saved yet. When there is, it's saved over them, and what they'd
/// become is kept as a `ConflictedCopy`.
/// Notes for an item that isn't made yet make it the first time there's something to save.
/// What the editor types comes in through `typed(_:)`, kept apart from `text`, so a keystroke
/// changes nothing views watch.
@MainActor
@Observable
public final class NoteDraft {

    /// The item the notes are in, or nil until it's made.
    public private(set) var itemID: UUID?
    /// The notes as read from the store, or as set here: what the editor is given to show.
    public var text: String {
        didSet {
            typedText = nil
            guard text != oldValue else { return }
            scheduleSave()
        }
    }
    /// Why the last save failed, if it did.
    public private(set) var problem: String?

    @ObservationIgnored private let container: ModelContainer
    /// How long after typing stops the notes are saved.
    @ObservationIgnored private let saveDelay: Duration
    /// Makes the item, in the context it's given, when there's no `itemID`.
    @ObservationIgnored private let make: (@MainActor (ModelContext) -> Item)?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var hasUnsaved = false
    /// What's been typed in the editor since the notes were last read from the store.
    @ObservationIgnored private var typedText: String?
    /// The notes as they were last read from the store or saved to it.
    @ObservationIgnored private var base: String
    @ObservationIgnored nonisolated(unsafe) private var observer: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var saveObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "editing")

    /// The notes of the item with `itemID`: `text` when it's given, as the item's notes already
    /// loaded, or else read from the store. Making one is cheap, since a view can make it each
    /// time it's worked out: it reads nothing it isn't given, and watches for sync once there's
    /// something to save.
    public init(container: ModelContainer, itemID: UUID, text: String? = nil, saveDelay: Duration = .seconds(2)) {
        self.container = container
        self.saveDelay = saveDelay
        self.itemID = itemID
        make = nil
        let text = text ?? Self.item(itemID, in: ModelContext(container))?.body ?? ""
        self.text = text
        base = text
        observeSaves()
    }

    /// Notes for an item that `make` makes when there's first something to save.
    public init(container: ModelContainer, saveDelay: Duration = .seconds(2), making make: @escaping @MainActor (ModelContext) -> Item) {
        self.container = container
        self.saveDelay = saveDelay
        itemID = nil
        self.make = make
        text = ""
        base = ""
        observeSaves()
    }

    /// Reads the notes again after each save to the store.
    private func observeSaves() {
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Saves before sync runs, from the first time there's something to save.
    private func observeSync() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .willSync, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let saveObserver { NotificationCenter.default.removeObserver(saveObserver) }
    }

    /// The notes as they are now: what's been typed, or else `text`.
    public var current: String { typedText ?? text }

    public var isEmpty: Bool { current.isEmpty }

    /// Takes what's been typed in the editor, to save once typing stops.
    public func typed(_ value: String) {
        guard value != current else { return }
        typedText = value
        scheduleSave()
    }

    private func scheduleSave() {
        hasUnsaved = true
        observeSync()
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Saves now, if anything's changed since the last save.
    public func save() {
        saveTask?.cancel()
        guard hasUnsaved else { return }
        let context = ModelContext(container)
        let item: Item
        if let itemID {
            guard let found = Self.item(itemID, in: context) else {
                problem = "This item was deleted, so what you typed can't be saved."
                return
            }
            item = found
        } else if let make {
            guard !current.isEmpty else {
                hasUnsaved = false
                return
            }
            item = make(context)
        } else {
            return
        }
        do {
            if item.body != base, item.body != current {
                context.insert(ConflictedCopy(recordType: Item.recordType, recordName: item.recordName, field: "body", text: item.body))
            }
            item.body = current
            item.modifiedAt = .now
            try context.save()
            itemID = item.id
            base = current
            hasUnsaved = false
            problem = nil
        } catch {
            log.error("Couldn't save notes: \(error.localizedDescription, privacy: .public)")
            problem = "Couldn't save these notes. \(error.localizedDescription)"
        }
    }

    /// Reads the notes again after sync changed them, unless there's typing not saved yet, which
    /// will be saved over them.
    public func reload() {
        guard !hasUnsaved, let itemID, let item = Self.item(itemID, in: ModelContext(container)) else { return }
        let stored = item.body
        base = stored
        guard stored != current else { return }
        typedText = nil
        text = stored
        saveTask?.cancel()
        hasUnsaved = false
    }

    private static func item(_ id: UUID, in context: ModelContext) -> Item? {
        try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }
}
