import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Puts each of `items` in `place`, with the steps `MoveSteps` gives it, as one decision named
    /// `name` that can be undone, and gives back those it moved. Undo marks a done item it opened
    /// again done again, as it does after Mark as Not Done. Those that need someone to wait for
    /// and have no one are asked who, as Move to Waiting asks, once the rest is done. Items it
    /// can't put there, or that are there already, are left as they are.
    @discardableResult
    func move(_ items: [Item], to place: MovePlace, named name: String) -> [Item] {
        let planned = items.compactMap { item in
            MoveSteps.steps(for: item, to: place, today: today, doneSince: Self.isColumn(place) ? boardDoneSince : doneSince).flatMap {
                $0.isEmpty ? nil : (item, $0)
            }
        }
        guard !planned.isEmpty else { return [] }
        let asking = grouping(named: name) {
            let reopening = planned.filter { $0.1.first == .reopen && $0.0.takesDone }.map(\.0)
            if !reopening.isEmpty { toggleDone(reopening) }
            var undos: [Clarifier.Undo] = []
            var asking: [Item] = []
            for (item, steps) in planned {
                var rest = reopening.contains { $0 === item } ? Array(steps.dropFirst()) : steps
                if rest.contains(.waitFor), item.waitingFor == nil {
                    rest.removeAll { $0 == .waitFor }
                    asking.append(item)
                }
                undos += MoveSteps.make(rest, to: item, today: today).undos
            }
            save()
            register(undos, named: name)
            return asking
        }
        if !asking.isEmpty { askingWaitingFor = asking }
        return planned.map(\.0)
    }

    /// Whether `place` is a column of the board.
    private static func isColumn(_ place: MovePlace) -> Bool {
        if case .column = place { true } else { false }
    }

    /// Whether rows with `ids` can be dropped on the Overview's `column`: a move there changes
    /// something for one of them.
    func canDrop(_ ids: [UUID], on column: OverviewColumn) -> Bool {
        items(Set(ids)).contains { MoveSteps.steps(for: $0, to: .column(column), today: today, doneSince: boardDoneSince)?.isEmpty == false }
    }

    /// Moves dragged rows into the Overview's `column` at once, with whatever that takes, and puts
    /// them where they were dropped: at `index` among `rows`, the part of the column they were
    /// dropped in, whose parts are `sections`, and into the part's `group`. One step named for the
    /// move. They stay selected there. False when none of them can go there. When the column's
    /// list requires a detail one of them lacks, it's asked for first (`requiring`).
    @discardableResult
    func drop(
        _ drags: [ItemsDrag], into column: OverviewColumn, at index: Int = 0, in rows: [ListRow] = [], of sections: [[ListRow]] = [],
        group: DropGroup? = nil
    ) -> Bool {
        let name = column.moveName
        let moving = items(drags).filter { MoveSteps.steps(for: $0, to: .column(column), today: today, doneSince: boardDoneSince)?.isEmpty == false }
        guard !moving.isEmpty else { return false }
        requiring(moving, into: column.list, named: name) { [weak self] _ in
            self?.dropNow(drags, into: column, at: index, in: rows, of: sections, group: group)
        }
        return true
    }

    @discardableResult
    private func dropNow(
        _ drags: [ItemsDrag], into column: OverviewColumn, at index: Int, in rows: [ListRow], of sections: [[ListRow]], group: DropGroup?
    ) -> Bool {
        releaseHold()
        let name = column.moveName
        return grouping(named: name) {
            let moved = move(items(drags), to: .column(column), named: name)
            guard !moved.isEmpty else { return false }
            if let dropped = Clarifier.drop(moved, at: index, in: rows, of: sections, into: group) {
                save()
                register([dropped.undo], named: name)
            }
            selection = Set(moved.map(\.id))
            return true
        }
    }
}

extension AppModel {
    /// Starts a new item in quick entry for the Overview's `column`, as `entry(for:today:)` says.
    func newItem(inColumn column: OverviewColumn) {
        let entry = Self.entry(for: column, today: today)
        QuickEntryPanel.shared.show(defaults: entry.defaults, from: entry.page, done: entry.done)
    }

    /// How quick entry starts for an item added to the Overview's `column`: its details, the list
    /// it's taken to be opened from, which its symbol follows, and whether it's added done. In the
    /// Inbox; in Tasks; in Tasks scheduled for `today`, as from Agenda; in Waiting, asking
    /// who; and done, in Tasks. Each with the details `filter` narrows the lists to.
    static func entry(for column: OverviewColumn, today: LocalDate, filter: ActionsFilter = ActionsFilter()) -> (
        defaults: CaptureDetails, page: Page, done: Bool
    ) {
        switch column {
        case .inbox: (filter.defaults(in: .inbox), .inbox, false)
        case .actions: (filter.defaults(in: .action), .actions, false)
        case .today: (filter.defaults(in: .action, scheduled: today), .agenda, false)
        case .waiting: (filter.defaults(in: .waiting), .waiting, false)
        case .doneToday: (filter.defaults(in: .action), .actions, true)
        }
    }
}

/// Moves of the selected tiles to the column beside theirs: whether one can be made, and making
/// it, to the right with 1 and to the left with -1.
struct BoardMoves {
    let can: (Int) -> Bool
    let move: (Int) -> Bool
}

extension OverviewColumn {
    /// The column `step` columns along from `column` in `shown`, the columns the board shows in
    /// their order; nil past either end, or when `column` isn't shown.
    static func beside(_ column: OverviewColumn, step: Int, among shown: [OverviewColumn]) -> OverviewColumn? {
        guard let index = shown.firstIndex(of: column), shown.indices.contains(index + step) else { return nil }
        return shown[index + step]
    }

    /// The move's name, for Undo.
    /// The list a move into the column puts items in, for the details required there; nil for the
    /// Inbox and Done Today.
    var list: Bucket? {
        switch self {
        case .actions, .today: .action
        case .waiting: .waiting
        case .inbox, .doneToday: nil
        }
    }

    var moveName: String {
        switch self {
        case .inbox: "Move to Inbox"
        case .actions: "Move to Tasks"
        case .today: "Schedule for Today"
        case .waiting: "Move to Waiting"
        case .doneToday: "Mark as Done"
        }
    }
}
