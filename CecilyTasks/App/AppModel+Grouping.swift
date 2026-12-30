import Foundation
import TasksCore

extension AppModel {
    /// How `page`'s list is grouped, of the ways Tasks can be: nil for the Inbox by the day each
    /// came in, and for a page that isn't one of the lists still to plan.
    func grouping(of page: Page) -> ActionsGrouping? {
        switch page {
        case .inbox: inboxGrouping
        case .actions: actionsGrouping
        case .someday: somedayGrouping
        default: nil
        }
    }

    /// Groups `page`'s list by `grouping`.
    func setGrouping(_ grouping: ActionsGrouping, of page: Page) {
        switch page {
        case .inbox: inboxGrouping = grouping
        case .actions: actionsGrouping = grouping
        case .someday: somedayGrouping = grouping
        default: break
        }
    }
}

/// A part of a list grouped by `ActionsGrouping`, or the Inbox's by the day: its ID, its heading,
/// if it shows one, and the rows dropped among its rows can move into.
struct ListPart {
    let id: String
    let header: ItemTableHeader?
    let dropGroup: DropGroup?
}

extension ListPart {
    /// `groups`, each with its rows from `rows`, headed as Tasks heads them (`ActionsGroupHeading`),
    /// those with no rows left out.
    static func parts(_ groups: [ListGroup], narrowedToArea: Bool, rows: ([Item]) -> [ListRow]) -> [(ListPart, [ListRow])] {
        groups.compactMap { group in
            let made = rows(group.items)
            guard !made.isEmpty else { return nil }
            let header = ActionsGroupHeading.tableHeader(group.heading, narrowedToArea: narrowedToArea)
            return (ListPart(id: group.id, header: header, dropGroup: group.dropGroup), made)
        }
    }
}
