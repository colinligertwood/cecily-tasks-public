import Foundation

/// The items an open item lists below its notes: a task's subtasks, in their order, or the tasks
/// that came out of a meeting, in the order they were made. Those dropped or in the Trash are left
/// out, and so are those done before today, unless every done one is shown; with how many there
/// are and how many aren't done.
public struct SubItemList {
    /// The order of the items.
    public enum Order: Sendable {
        /// The order they were put in, as a task's subtasks are.
        case list
        /// The order they were made in, as a meeting's tasks are.
        case made
    }

    /// The items shown, in their order.
    public private(set) var items: [Item] = []
    /// Their rows, under `task` when there is one.
    public private(set) var rows: [ListRow] = []
    /// How many there are, shown or not.
    public private(set) var total = 0
    /// How many aren't done.
    public private(set) var open = 0
    /// Whether some done ones are left out, or every done one is shown.
    public private(set) var hasOlder = false

    public init() {}

    /// `found`, the items under `task` or from a meeting, as the open item lists them, with every
    /// done one when `showsAllDone`, and otherwise those done since `doneSince`.
    public init(_ found: [Item], under task: Item? = nil, order: Order, showsAllDone: Bool, doneSince: Date?) {
        let kept = found.filter { !$0.isTrashed && $0.status != .dropped }
            .sorted {
                switch order {
                case .list: ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt)
                case .made: $0.createdAt < $1.createdAt
                }
            }
        items = kept.filter { showsAllDone || $0.isCurrent(doneSince: doneSince) }
        rows = items.map { ListRow(item: $0, under: task) }
        total = kept.count
        open = kept.count { $0.status == .open }
        hasOlder = items.count < kept.count || showsAllDone
    }
}
