import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Saves a decision and registers its undo under `name`.
    func record(_ undo: Clarifier.Undo?, named name: String) {
        guard let undo else { return }
        save()
        register([undo], named: name)
    }

    /// Adds an action to follow up each waiting item, at the top of Tasks in Calls.
    func nudge(_ items: [Item]) {
        let undos = items.filter { $0.list == .waiting }.map { Clarifier.nudge($0, in: context) }
        guard !undos.isEmpty else { return }
        save()
        register(undos, named: "Nudge")
    }

    /// Gives the items a repeat, described as `text`, or stops them repeating when `rule` is nil,
    /// as a step that can be undone.
    func setRepeat(_ items: [Item], _ rule: RepeatRule?, text: String) {
        setRepeats(items.map { ($0, rule, text) })
    }

    /// Changes the repeat of items that already repeat, moving each to the new rule's first date
    /// from today: for all upcoming copies, or with `thisOneOnly`, for these copies only, keeping
    /// their rules. One step that can be undone.
    func changeRepeat(_ items: [Item], to rule: RepeatRule, text: String, thisOneOnly: Bool) {
        hold(items)
        let undos = items.map { item in
            let records: [any SyncModel] = [item] + [item.repeatRule].compactMap { $0 }
            return Clarifier.Undo(records, title: item.title)
        }
        for item in items {
            RepeatCopies.change(item, to: rule, text: text, thisOneOnly: thisOneOnly, today: today, in: context)
        }
        save()
        register(undos, named: thisOneOnly ? "Change This One" : ItemField.repeats.undoName)
    }

    /// Closes the repeating items without marking them done, and makes their next copies.
    func skip(_ items: [Item]) {
        takingOut(items)
        record(RepeatCopies.skip(items, today: today, in: context), named: "Skip This One")
    }

    /// Gives each item its repeat, and registers putting back the ones they had.
    private func setRepeats(_ repeats: [(item: Item, rule: RepeatRule?, text: String)]) {
        hold(repeats.map(\.item))
        let before = repeats.map { ($0.item, $0.item.repeatRule?.rule, $0.item.repeatRule?.naturalText ?? "") }
        for (item, rule, text) in repeats { item.setRepeat(rule, text: text, in: context) }
        save()
        register(named: ItemField.repeats.undoName) { [weak self] in self?.setRepeats(before) }
    }

    /// Moves Someday's items to Tasks, and makes its projects active.
    func activate(_ items: [Item]) {
        requiring(items, into: .action, named: "Activate") { [weak self] _ in
            self?.takingOut(items)
            self?.record(Clarifier.activate(items), named: "Activate")
        }
    }

    /// Moves waiting items to Tasks, to do them yourself.
    func takeBack(_ items: [Item]) {
        requiring(items, into: .action, named: "Take Back") { [weak self] _ in
            self?.takingOut(items)
            self?.record(Clarifier.takeBack(items), named: "Take Back")
        }
    }

    /// Drops the task, with its subtasks out of every list.
    func drop(_ project: Item) {
        takingOut([project])
        record(Clarifier.drop(project), named: "Drop")
        if openItem == project.id { back() }
    }

    /// Hides the item until `day`, or shows it now when `day` is nil.
    func hide(_ item: Item, until day: LocalDate?) {
        let name = day == nil ? "Show Now" : item.isProject ? "Hide Task" : "Hide Item"
        hold([item])
        record(Clarifier.hide(item, until: day), named: name)
        if day != nil, openItem == item.id { back() }
    }

    /// What dragging `item`'s row carries, when the drag starts: every selected row when it's one
    /// of them, otherwise its own. `group` is the list's group it's dragged from.
    func dragged(_ item: Item, from group: DropGroup? = nil) -> ItemsDrag {
        drag.ids = selection.contains(item.id) ? Array(selection) : [item.id]
        drag.from = group
        return ItemsDrag(ids: drag.ids)
    }

    /// Whether any of the rows being dragged can go under `parent`, before its sub-item `before`.
    func canDrop(onto parent: Item, before: Item?) -> Bool {
        items(Set(drag.ids)).contains { Self.canGo($0, under: parent, before: before) }
    }

    /// Whether `item` can go under `parent`, before its sub-item `before`: as a new sub-item, or
    /// moving among `parent`'s own.
    private static func canGo(_ item: Item, under parent: Item, before: Item?) -> Bool {
        Clarifier.canMake(item, aSubItemOf: parent) || (before != nil && item.parent?.id == parent.id && item.id != before?.id)
    }

    func items(_ drags: [ItemsDrag]) -> [Item] {
        items(Set(drags.flatMap(\.ids)))
    }

    func items(_ ids: Set<UUID>) -> [Item] {
        let found = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        return found.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    /// Puts dragged rows dropped on the line before `rows[index]`, or after the last, in the
    /// list's order, so its other parts keep theirs (`Clarifier.place(_:at:in:of:)`). A project's
    /// list, given as `project`, takes them in. Dropped into another of the list's groups, `group`,
    /// they're moved into it (`Clarifier.regroup`), unless it's one rows can't be moved into.
    func drop(_ drags: [ItemsDrag], at index: Int, in rows: [ListRow], project: Item? = nil, into group: DropGroup? = nil) {
        releaseHold()
        let sections = arrangeableRows.contains(rows) ? arrangeableRows : [rows]
        guard
            let dropped = Clarifier.drop(
                items(drags), at: index, in: rows, of: sections, project: project, into: group, from: drag.from)
        else { return }
        record(dropped.undo, named: dropped.name)
        selection = []
    }

    /// Puts the dragged rows under `parent`, before its sub-item `before` or after the others,
    /// and shows them under it in the lists while they're selected (`hold(_:under:named:)`). False
    /// when none of them can go there.
    @discardableResult
    func drop(_ drags: [ItemsDrag], onto parent: Item, before: Item? = nil) -> Bool {
        guard let dropped = Clarifier.drop(items(drags), onto: parent, before: before) else { return false }
        record(dropped.undo, named: dropped.name)
        if dropped.madeSubItems, openItem == nil {
            hold(dropped.items, under: parent, named: dropped.name)
        } else {
            selection = []
        }
        return true
    }

    /// Raises the dragged rows at `event`, making its item when there's none, as one decision
    /// that can be undone. False when they can't be raised there.
    @discardableResult
    func drop(_ drags: [ItemsDrag], on event: CalendarEvent) -> Bool {
        guard let undo = AgendaEvents.raise(items(drags), at: event, in: context) else { return false }
        record(undo, named: ItemField.raiseAt.undoName)
        return true
    }

    /// The Inbox, oldest first.
    func inbox() -> [Item] {
        let descriptor = FetchDescriptor<Item>(predicate: InboxList.open, sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Makes a change to an area, with one of its setters, and saves it.
    func edit(_ area: Area, _ change: (Area) -> Void) {
        change(area)
        save()
    }

    /// Makes a change to a context, with one of its setters, and saves it.
    func edit(_ context: Context, _ change: (Context) -> Void) {
        change(context)
        save()
    }
}
