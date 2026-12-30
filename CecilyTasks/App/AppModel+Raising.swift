import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Ticks `item` as raised at `meeting`, or unticks it, as a step that can be undone. While Show
    /// Done is off, its row is held where it is once it's raised, as a row marked done is.
    func toggleRaised(_ item: Item, at meeting: Item) {
        toggleRaised([item], at: meeting)
    }

    /// Unticks `items` at `meeting` when they're all raised there, or otherwise ticks them all, as
    /// one step that can be undone, holding their rows while Show Done is off, as `toggleRaised(_:at:)`
    /// does for one.
    func toggleRaised(_ items: [Item], at meeting: Item) {
        record(Raisings.toggleRaised(items, at: meeting, in: context), named: "Mark as Raised")
        let raised = Set(items.filter { Raisings.isRaised($0, at: meeting) }.map(\.id))
        if !showsDone, !raised.isEmpty { hold = Hold(rows: raised.union(hold?.rows ?? [])) }
    }

    /// The meeting whose To Raise list the open item or event in front shows: the open item, or
    /// the note the open event is linked to.
    var openMeeting: Item? {
        if let item = openTask { return item }
        guard let event = openEvent else { return nil }
        let notes = FetchDescriptor<Item>(predicate: ReferenceList.openNotes)
        return AgendaEvents.linkedNote(for: event, in: (try? context.fetch(notes)) ?? [])
    }

    /// The rows selected in the open meeting's To Raise list, with the meeting, for the Item menu's
    /// Mark as Raised: nil unless every one selected is there and isn't done.
    var raisingCommand: (items: [Item], meeting: Item)? {
        guard !openSubtasks.isEmpty, let meeting = openMeeting else { return nil }
        let items = commandItems
        guard !items.isEmpty, items.allSatisfy({ !$0.isDone && Raisings.isInList($0, at: meeting) }) else { return nil }
        return (items, meeting)
    }

    /// Takes `meeting` off `items` when every one is still to be raised there, or otherwise raises
    /// them all there, as a step that can be undone.
    func toggleRaiseAt(_ meeting: Item, for items: [Item]) {
        hold(items)
        record(Raisings.toggle(meeting, for: items, in: context), named: ItemField.raiseAt.undoName)
    }

    /// Raises the dragged rows at `meeting`, after what's there. False when there's nothing to
    /// raise.
    @discardableResult
    func raise(_ drags: [ItemsDrag], at meeting: Item) -> Bool {
        guard let undo = Raisings.add(items(drags), at: meeting, in: context) else { return false }
        record(undo, named: ItemField.raiseAt.undoName)
        return true
    }

    /// Whether any of the rows being dragged can be raised at `meeting`.
    func canRaiseDragging(at meeting: Item) -> Bool {
        Raisings.canAdd(items(Set(drag.ids)), at: meeting)
    }

    /// Does what the dragged rows dropped on `target`'s row do: raises them at it when it's a
    /// meeting, and otherwise puts them under it. False when they can't go there.
    @discardableResult
    func drop(_ drags: [ItemsDrag], onRowOf target: Item) -> Bool {
        target.isMeeting ? raise(drags, at: target) : drop(drags, onto: target)
    }

    /// Puts the dragged rows before `rows[index]` in `meeting`'s list, or after the last, raising
    /// there any that aren't.
    func place(_ drags: [ItemsDrag], at index: Int, in rows: [ListRow], meeting: Item) {
        let moving = items(drags)
        let next = rows[index...].first { row in !row.isSubItem && !moving.contains { $0.id == row.id } }?.item
        record(Raisings.place(moving, before: next, at: meeting, in: context), named: "Reorder To Raise")
    }
}
