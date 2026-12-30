import Foundation
import Observation
import SwiftData

/// An update for a journal being written, about an item or about the day: a draft kept on the
/// device, by what it's about, until it's added, so it's there again after its window closes or
/// the app quits. Adding it writes it to the journal, at that moment, and starts the next, empty.
/// An update about an item that isn't made yet makes it as it's added.
/// What the editor types comes in through `typed(_:)`; views see only whether there's anything to
/// add, and when an update was added.
@MainActor
@Observable
public final class JournalUpdate {
    /// Makes the item an update is about, in the context it's given, with the undo that takes it
    /// away again.
    public typealias Making = @MainActor (ModelContext) -> (item: Item, undo: Clarifier.Undo?)

    /// The item it's about; nil for the day.
    public let itemID: UUID?
    /// Goes up each time an update is added, so the editor can start again empty.
    public private(set) var generation = 0
    /// Whether there's something to add.
    public private(set) var hasText: Bool
    /// Why the last update couldn't be added, if it couldn't.
    public private(set) var problem: String?

    @ObservationIgnored private var text: String
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: Calendar
    /// Makes the item when there's none with `itemID` as the update is added.
    @ObservationIgnored public var making: Making?

    /// An update about the item with `itemID`, or about the day with nil. With `making`, the item
    /// is made by it as the update is added, when there's none with `itemID`.
    public init(
        container: ModelContainer, itemID: UUID?, defaults: UserDefaults = .standard, calendar: Calendar = .current,
        making: Making? = nil
    ) {
        self.container = container
        self.itemID = itemID
        self.defaults = defaults
        self.calendar = calendar
        self.making = making
        let draft = defaults.string(forKey: Self.key(for: itemID)) ?? ""
        text = draft
        hasText = !Self.isBlank(draft)
    }

    /// The update as written so far.
    public var current: String { text }

    /// Takes what's been typed, and keeps it as the draft.
    public func typed(_ value: String) {
        guard value != text else { return }
        text = value
        if value.isEmpty {
            defaults.removeObject(forKey: Self.key(for: itemID))
        } else {
            defaults.set(value, forKey: Self.key(for: itemID))
        }
        let has = !Self.isBlank(value)
        if has != hasText { hasText = has }
    }

    /// Writes the update to the journal at `now`, and starts the next, empty. The undos that take
    /// it away again: the item's, when it was made for it, then the entry's. Nil when there's
    /// nothing to add, or it couldn't be added.
    @discardableResult
    public func add(at now: Date = .now) -> [Clarifier.Undo]? {
        guard hasText else { return nil }
        let context = ModelContext(container)
        do {
            let id = itemID
            var item = try id.flatMap { id in try context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first }
            var undos: [Clarifier.Undo] = []
            if item == nil, let making {
                let made = making(context)
                item = made.item
                if let undo = made.undo { undos.append(undo) }
            }
            let minutes = try context.fetch(FetchDescriptor<AppSettings>()).first?.dayBoundaryTime
            let entry = Journal.write(text, about: item, in: context, at: now, boundary: DayBoundary(minutes: minutes ?? 4 * 60), calendar: calendar)
            if item == nil, let id { entry.itemID = id }
            try context.save()
            problem = nil
            typed("")
            generation += 1
            return undos + [Journal.undoAdding(entry.id)]
        } catch {
            problem = "Couldn't add this entry. \(error.localizedDescription)"
            return nil
        }
    }

    /// Where the draft about the item with `itemID`, or about the day, is kept.
    static func key(for itemID: UUID?) -> String {
        "journal-update-\(itemID?.uuidString ?? "day")"
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
