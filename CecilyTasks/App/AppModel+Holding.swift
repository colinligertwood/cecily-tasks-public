import SwiftUI
import TasksCore

/// Selected rows kept where they show after a change that would move them or take them out of
/// their list, until the selection changes: changed rows where they were, or rows just put under
/// a task, nested under it.
struct Hold: Equatable {
    let id = UUID()
    /// The rows held, by their items' IDs.
    let rows: Set<UUID>
    /// The task the rows were just put under, and what Edit ▸ Undo calls the move.
    var task: UUID?
    var name: String?
}

extension AppModel {
    /// Holds the rows of `items` that are selected where they show, for a change to them. Rows
    /// held already stay as they are.
    func hold(_ items: [Item]) {
        let held = Set(items.map(\.id)).intersection(selection)
        guard !held.isEmpty else { return }
        if let hold, held.isSubset(of: hold.rows) { return }
        hold = Hold(rows: held.union(hold?.rows ?? []))
    }

    /// Shows `moved`, selected, nested under `task` in every list, with the task kept where it
    /// was, until the selection changes.
    func hold(_ moved: [Item], under task: Item, named name: String) {
        withAnimation {
            selection = Set(moved.map(\.id))
            hold = Hold(rows: Set(moved.map(\.id)), task: task.id, name: name)
        }
    }

    /// Undoes the move whose rows are held under a task, when it's still the last thing done, and
    /// lets the lists catch up.
    func undoMoveUnderTask() {
        withAnimation {
            if let hold, hold.task != nil, undoManager?.undoActionName == hold.name { undoManager?.undo() }
            hold = nil
        }
    }

    /// Lets the lists catch up with the held rows, with animation.
    func releaseHold() {
        guard hold != nil else { return }
        withAnimation { hold = nil }
    }

    /// Lets go of `items`' rows, before a command takes them out of their list, and remembers
    /// them, so the selection moves on to the row after them (`keptSelection(before:now:)`).
    func takingOut(_ items: [Item]) {
        let ids = Set(items.map(\.id))
        takenOut = ids
        if let hold, !hold.rows.isDisjoint(with: ids) { self.hold = nil }
    }

    /// The task to keep in its list while rows are held under it.
    var keptWhileHeld: Set<UUID> {
        hold?.task.map { [$0] } ?? []
    }

    /// The selection once the list showing goes from rows `before` to `now`: the selected rows
    /// still there; the row after them when a command took them out; or else nothing. An event
    /// selected in the calendar stays selected.
    func keptSelection(before: [UUID], now: [UUID]) -> Set<UUID> {
        let events = selection.intersection(mainWindow.calendarEvents)
        return keptSelection(selection.subtracting(events), before: before, now: now).union(events)
    }

    /// What's left of `selected` once a list's rows have gone from `before` to `now`, as
    /// `keptSelection(before:now:)` keeps a list's selection.
    func keptSelection(_ selected: Set<UUID>, before: [UUID], now: [UUID]) -> Set<UUID> {
        ListSelection.kept(selected, before: before, now: now, takenOut: takenOut)
    }
}

/// Keeps a list's held rows (`AppModel.hold`) where they show: it remembers the list's rows by
/// part as last shown, and where the held ones were when the hold began. Parts are told apart by
/// a key of type `Key`.
@MainActor
final class RowHolder<Part, Key: Hashable> {
    private var shown: [(Part, [ListRow])] = []
    private var places: (hold: UUID, places: HeldPlaces<Part, Key>)?

    /// `parts` as the list shows them while `hold` lasts: rows held in place where they were last
    /// shown, or rows held under a task nested under it.
    func rows(_ parts: [(Part, [ListRow])], hold: Hold?, key: (Part) -> Key) -> [(Part, [ListRow])] {
        var result = parts
        if let hold, let task = hold.task {
            places = nil
            result = Array(zip(parts.map(\.0), ListRow.nesting(parts.map(\.1), under: task, moved: hold.rows)))
        } else if let hold {
            if places?.hold != hold.id { places = (hold.id, ListRow.places(of: hold.rows, in: shown, key: key)) }
            if let places { result = ListRow.holding(parts, at: places.places, key: key) }
        } else {
            places = nil
        }
        shown = result
        return result
    }
}
