import Foundation
import SwiftData
import TasksCore

/// A detail a key or a menu asks to edit: the title, the list, or one of the details.
enum DetailRequest: Equatable {
    case title
    case list
    case field(ItemField)
}

extension AppModel {
    /// The items the Item menu and its keys act on: the subtasks selected in the open item, the
    /// open item, or else the selected rows.
    var commandItems: [Item] {
        if activeWindow.entry != nil { return [] }
        if !openSubtasks.isEmpty {
            let ids = Array(openSubtasks)
            return (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        }
        if let item = openTask { return [item] }
        let ids = Array(selection)
        guard !ids.isEmpty else { return [] }
        return (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
    }

    /// Does to dragged rows what dropping them on `page` in the sidebar does, as the command
    /// would: rows it takes out of the list leave it, and the row after them is selected. False
    /// when it can't.
    @discardableResult
    func drop(_ drags: [ItemsDrag], on page: Page) -> Bool {
        guard let action = page.dropAction else { return false }
        let dropped = items(drags)
        guard can(action, dropped) else { return false }
        perform(action, dropped)
        return true
    }

    /// Whether `action` does something to `items` today (`ItemAction.applies(to:today:doneSince:)`),
    /// and for moving rows in their list, whether the part of the list showing them lets them move.
    func can(_ action: ItemAction, _ items: [Item]) -> Bool {
        guard case .arrange(let move) = action else { return action.applies(to: items, today: today, doneSince: doneSince) }
        guard !items.isEmpty, openItem == nil, let rows = arrangeableRows(of: items) else { return false }
        guard arrangeableReorders || (move != .up && move != .down) else { return false }
        return Clarifier.canArrange(items, move, in: rows)
    }

    /// The part of the list showing that has all of `items`, for moving them; nil when there's
    /// none.
    private func arrangeableRows(of items: [Item]) -> [ListRow]? {
        arrangeableRows.first { rows in items.allSatisfy { item in rows.contains { $0.id == item.id } } }
    }

    /// Moves `items` to `bucket`'s list from the List detail's menu, as Move To does, holding their
    /// rows where they show until the selection changes.
    func changeList(of items: [Item], to bucket: Bucket) {
        let asks = bucket == .waiting && Self.movingToWaiting(items).contains { $0.waitingFor == nil }
        requiring(items, into: bucket, named: "Move to \(bucket.listName)", asksWaitingFor: asks) { [weak self] person in
            guard let self else { return }
            if let person {
                moveToWaiting(items, for: person)
            } else {
                perform(.move(bucket), items)
            }
            takenOut = []
            hold(items)
        }
    }

    /// Does `action` to `items`, when it can.
    func perform(_ action: ItemAction, _ items: [Item]) {
        guard can(action, items) else { return }
        switch action {
        case .done: toggleDone(items)
        case .today: startToday(items)
        case .move(.waiting): moveToWaiting(items)
        case .move(let bucket): move(items, to: bucket)
        case .trash: file(items, ClarifyOutcome(.trash))
        case .putBack: putBack(items)
        case .showNow: if let item = items.first { hide(item, until: nil) }
        case .skip: skip(items)
        case .activate: activate(items)
        case .nudge: nudge(items)
        case .takeBack: takeBack(items)
        case .drop: if let item = items.first { drop(item) }
        case .copyOpenSubtasks: if let item = items.first { copyOpenSubtasks(of: item) }
        case .addAttachment: attachingTo = items.first
        case .arrange(let move):
            guard let rows = arrangeableRows(of: items) else { return }
            let name = action.name(for: items)
            releaseHold()
            record(Clarifier.arrange(items, move, in: rows, order: ListRow.order(arrangeableRows)), named: name)
            if move == .intoAbove, let task = items.first?.parent { hold(items, under: task, named: name) }
        }
    }

    /// Moves the items to `bucket` from wherever they are, each the way its list does: filed from
    /// the Inbox and Notes, activated from Someday, taken back from Waiting, and a task with
    /// subtasks moved to Someday with them. Those lacking a detail required there are asked for
    /// it first (`requiring`).
    private func move(_ items: [Item], to bucket: Bucket) {
        if bucket == .waiting {
            moveToWaiting(items)
            return
        }
        let moving = items.filter { $0.list != bucket }
        guard !moving.isEmpty else { return }
        requiring(moving, into: bucket, named: "Move to \(bucket.listName)") { [weak self] _ in self?.moveNow(moving, to: bucket) }
    }

    private func moveNow(_ moving: [Item], to bucket: Bucket) {
        takingOut(moving)
        let undos = Clarifier.move(moving, to: bucket, today: today)
        save()
        register(undos, named: "Move to \(bucket.listName)")
        if bucket == .someday, let open = openItem, moving.contains(where: { $0.id == open && $0.isProject }) { back() }
    }

    /// Goes to `page`, as choosing it in the sidebar does, Agenda as the board while it's shown that
    /// way; on Agenda's list already, to today.
    func go(to page: Page) {
        let page = page == .agenda ? agendaPage : page
        if page == .agenda, self.page == .agenda, searchText.isEmpty, openItem == nil, openEvent == nil {
            pickToday()
            return
        }
        show(page)
        searchText = ""
        isSearching = false
    }

    /// Moves the items to Waiting: at once when each has someone it's waiting for, or else after
    /// asking who (`askingWaitingFor`). Those lacking a detail required there are asked for it
    /// first, with who they're waiting for (`requiring`).
    func moveToWaiting(_ items: [Item]) {
        let moving = Self.movingToWaiting(items)
        guard !moving.isEmpty else { return }
        let asks = moving.contains { $0.waitingFor == nil }
        requiring(moving, into: .waiting, named: "Move to Waiting", asksWaitingFor: asks) { [weak self] person in
            if let person {
                self?.moveToWaiting(moving, for: person)
            } else {
                self?.moveToWaitingNow(moving)
            }
        }
    }

    private func moveToWaitingNow(_ moving: [Item]) {
        if moving.allSatisfy({ $0.waitingFor != nil }) {
            file(moving, ClarifyOutcome(.waiting(person: "", followUp: nil)))
        } else {
            askingWaitingFor = moving
        }
    }

    /// Moves the items to Waiting, all waiting for `person` in place of anyone named before, when
    /// it's a name.
    func moveToWaiting(_ items: [Item], for person: String) {
        let person = person.trimmingCharacters(in: .whitespacesAndNewlines)
        let moving = Self.movingToWaiting(items)
        guard !person.isEmpty, !moving.isEmpty else { return }
        file(moving, ClarifyOutcome(.waiting(person: person, followUp: nil)))
    }

    /// The items that can move to Waiting: not there already or in the Trash, and not a note with
    /// subtasks.
    static func movingToWaiting(_ items: [Item]) -> [Item] {
        items.filter { $0.list != .waiting && $0.canWait }
    }

    /// Whether `request` applies to every item the keys act on (`canEdit(_:of:)`).
    func canEdit(_ request: DetailRequest) -> Bool { canEdit(request, of: commandItems) }

    /// Whether `request` applies to all of `items`: the title to one item, and a detail to items
    /// that all have it.
    func canEdit(_ request: DetailRequest, of items: [Item]) -> Bool {
        guard !items.isEmpty else { return false }
        return switch request {
        case .title: items.count == 1 && !items[0].isTrashed
        case .list: items.allSatisfy { !$0.isTrashed }
        case .field(let field): items.allSatisfy { $0.inspectableFields.contains(field) }
        }
    }

    /// Opens `request`'s editor: for the main window's selected rows, on the first of them, and for
    /// what's open in an item's window, in its inspector, showing it if it's hidden.
    func edit(_ request: DetailRequest) {
        guard canEdit(request) else { return }
        guard activeWindow.root != nil else {
            mainWindow.rowEditor?.edit(request, of: commandItems)
            return
        }
        showsInspector = true
        detailRequest = request
    }
}
