import Foundation
import SwiftData

/// How the Trash is grouped: by when each item was trashed, or by the list it came from.
public enum TrashGrouping: String, CaseIterable, Sendable {
    case trashed
    case list

    public var name: String {
        switch self {
        case .trashed: "By Date Trashed"
        case .list: "By List It Came From"
        }
    }
}

/// The Trash: what's been moved to it, which keeps its list and is put back there, and is
/// deleted when it's emptied or 30 days after it was trashed.
public enum TrashList {
    /// How long an item stays in the trash.
    public static let keptFor: TimeInterval = 30 * 86400

    /// What was moved to the trash, most recently trashed first.
    public static func items(_ items: [Item]) -> [Item] {
        items.filter(\.isTrashed).sorted { trashed($0) > trashed($1) }
    }

    /// When the item was trashed: for one trashed before that was kept, when it last changed.
    public static func trashed(_ item: Item) -> Date {
        item.trashedAt ?? item.modifiedAt
    }

    /// One of the Trash's parts: its ID, its heading, and its items in the Trash's order.
    public struct Group: Identifiable {
        public let id: String
        public let name: String
        public let items: [Item]
    }

    /// The lists items come back to, in the sidebar's order, for grouping by where they came from.
    public static let lists: [Bucket] = [.waiting, .inbox, .action, .someday, .reference]

    /// `items`, in the Trash's order, grouped by `grouping`: by when each was trashed, in the
    /// Inbox's periods (`InboxList.Period`), with days starting at `boundary`; or by the list it came
    /// from and goes back to (`destination`), in the sidebar's order. Parts with nothing are left
    /// out.
    public static func groups(
        _ items: [Item], by grouping: TrashGrouping, today: LocalDate, boundary: DayBoundary, in calendar: Calendar
    ) -> [Group] {
        switch grouping {
        case .trashed:
            let byPeriod = Dictionary(grouping: items) {
                InboxList.period(of: boundary.day(at: trashed($0), in: calendar), today: today, in: calendar)
            }
            return byPeriod.keys.sorted().compactMap { period in
                byPeriod[period].map { Group(id: "trashed-\(period.id)", name: period.name, items: $0) }
            }
        case .list:
            let byList = Dictionary(grouping: items, by: destination)
            return lists.compactMap { list in byList[list].map { Group(id: "from-\(list)", name: list.listName, items: $0) } }
        }
    }

    /// The list Put Back returns the item to: its own, or Waiting when it's waiting for someone.
    public static func destination(of item: Item) -> Bucket {
        item.isWaiting ? .waiting : item.bucket
    }

    /// Puts the item back in its list, with its subtasks.
    public static func putBack(_ item: Item, at now: Date = .now) {
        guard item.isTrashed else { return }
        item.bucket = item.bucket
        item.trashedAt = nil
        item.modifiedAt = now
    }

    /// Deletes everything in the trash, with its subtasks. The number of items deleted from it.
    @MainActor
    @discardableResult
    public static func empty(in context: ModelContext) -> Int {
        delete(in: context) { _ in true }
    }

    /// Deletes what was trashed more than `keptFor` before `now`, with its subtasks. The number
    /// of items deleted from the trash.
    @MainActor
    @discardableResult
    public static func deleteOld(in context: ModelContext, at now: Date = .now) -> Int {
        delete(in: context) { trashed($0) < now.addingTimeInterval(-keptFor) }
    }

    @MainActor
    private static func delete(in context: ModelContext, where expired: (Item) -> Bool) -> Int {
        let trash = Bucket.trash.rawValue
        let trashed = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.trashedAt != nil || $0.bucketRaw == trash }))) ?? []
        let deleting = trashed.filter(expired)
        for item in deleting { context.delete(item) }
        return deleting.count
    }
}
