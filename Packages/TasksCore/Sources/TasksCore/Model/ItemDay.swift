import Foundation
import SwiftData

/// What was done to one item on one day, on one device: what changed and when, where the item
/// was, and, on a day its notes changed, the notes as they were at that day's last change. Its
/// `id` is made from the item's, the day and the device's, so a device keeps one record for an
/// item each day and no two devices write the same one. It holds the item's ID rather than the
/// item, so it's kept after the item is deleted for good.
@Model
public final class ItemDay {
    @Attribute(.preserveValueOnDeletion) public var id: UUID = UUID()
    public var createdAt: Date = Date.now
    public var modifiedAt: Date = Date.now

    public var itemID: UUID?
    /// The day, as a date-only field is stored (`LocalDate.storedDate`).
    public var day: Date?
    /// The device the changes were made on.
    public var device: String = ""
    public var firstChangeAt: Date?
    public var lastChangeAt: Date?
    /// What changed, as `Change` raw values, each once, in the order they first changed.
    public var changesRaw: [String] = []

    /// The item's title as it was at the day's last change.
    public var title: String = ""
    /// The list it was in then, as a `Bucket` raw value.
    public var listRaw: String?
    /// The name of its area then.
    public var areaName: String?
    /// The title of the task it was under then.
    public var taskTitle: String?
    /// The meetings it was raised at that day, by their notes' titles.
    public var meetings: [String] = []
    /// Its notes at the day's last change, on a day they changed.
    public var notes: String?

    public init() {}

    /// The ID of the record for the item with `item` on `day`, from `device`.
    public static func id(item: UUID, day: LocalDate, device: String) -> UUID {
        UUID(hashing: "item \(item.uuidString) on \(day) from \(device)")
    }

    /// The ID of the copy of the notes of the item with `item`, made on `day` on `device`.
    public static func copyID(item: UUID, day: LocalDate, device: String) -> UUID {
        UUID(hashing: "notes of item \(item.uuidString) copied on \(day) from \(device)")
    }

    /// A copy of the item's notes as they were when recording started, rather than a day's
    /// changes: it has notes and records no change.
    public var isCopy: Bool { changesRaw.isEmpty && notes != nil }
}

extension ItemDay {
    /// Something about an item that changed on a day.
    public enum Change: String, CaseIterable, Sendable {
        case made
        case title
        case notes
        /// Its list, or its kind with it.
        case list
        case area
        /// The task it's under.
        case task
        /// What's under it.
        case subtasks
        case contexts
        /// Its scheduled day or time.
        case scheduled
        case due
        case hideUntil
        case followUp
        case waitingFor
        case promisedTo
        case time
        case energy
        case repeats
        case oneAtATime
        /// The meetings it's to be raised at.
        case raiseAt
        /// The calendar event it's linked to.
        case event
        /// The meeting it came out of.
        case fromMeeting
        case attachments
        /// Its place in its list.
        case order
        case done
        case reopened
        case dropped
        /// Raised at a meeting.
        case raised
        case trashed
        case putBack
        case deleted
    }

    /// What changed, in the order it first changed. Raw values this version doesn't know are left out.
    public var changes: [Change] {
        get { changesRaw.compactMap(Change.init) }
        set {
            var seen: Set<Change> = []
            changesRaw = newValue.filter { seen.insert($0).inserted }.map(\.rawValue)
        }
    }

    /// Adds `change` to what changed, unless it's there already.
    public func note(_ change: Change) {
        if !changesRaw.contains(change.rawValue) { changesRaw.append(change.rawValue) }
    }

    public var localDay: LocalDate? {
        get { day.map(LocalDate.init(day:)) }
        set { day = newValue?.storedDate }
    }

    public var list: Bucket? {
        get { listRaw.flatMap(Bucket.init) }
        set { listRaw = newValue?.rawValue }
    }
}
