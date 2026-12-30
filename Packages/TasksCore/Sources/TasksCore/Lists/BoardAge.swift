import Foundation
import SwiftData

/// How long an item has been where the Overview shows it, as a kanban board shows a card's age:
/// in the Inbox since it came in, in Actions since it was put there, and in Waiting since it
/// started waiting, by the last day its history records it arriving there; in the Inbox, by the
/// day it was captured when its history doesn't say. Today's and Done Today's ages aren't
/// worked out, as their dates say how long.
public enum BoardAge {
    /// The day `item` came to `column`, as `history`, the item's records, has it; nil when that
    /// isn't known.
    public static func since(_ item: Item, in column: OverviewColumn, history: [ItemDay], boundary: DayBoundary, calendar: Calendar) -> LocalDate? {
        let list: Bucket
        let arriving: Set<ItemDay.Change>
        switch column {
        case .inbox: (list, arriving) = (.inbox, [.made, .list])
        case .actions: (list, arriving) = (.action, [.made, .list])
        case .waiting: (list, arriving) = (.waiting, [.made, .list, .waitingFor])
        case .today, .doneToday: return nil
        }
        let arrived = history.filter { $0.itemID == item.id && $0.list == list && !arriving.isDisjoint(with: $0.changes) }.compactMap(\.localDay)
            .max()
        if let arrived { return arrived }
        return column == .inbox ? boundary.day(at: item.createdAt, in: calendar) : nil
    }

    /// The history records of the items with `ids`, from every device, by item.
    public static func history(of ids: [UUID], in context: ModelContext) -> [UUID: [ItemDay]] {
        guard !ids.isEmpty else { return [:] }
        let wanted: [UUID?] = ids
        let records = (try? context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { wanted.contains($0.itemID) }))) ?? []
        return Dictionary(grouping: records.filter { $0.itemID != nil }) { $0.itemID ?? UUID() }
    }

    /// An age in words, from the days it's been: "1 day", "5 days", "3 weeks", "2 months"; nil
    /// for less than a day.
    public static func words(days: Int) -> String? {
        switch days {
        case ..<1: nil
        case 1: "1 day"
        case ..<14: "\(days) days"
        case ..<63: "\(days / 7) weeks"
        default: "\(days / 30) months"
        }
    }
}
