import Foundation

/// A row in a list: an item, how many rows it's nested under, which indents it, the item of the
/// row it's directly under, whose details it needn't repeat, and whether it's dimmed: a subtask
/// after the first open one of a task that's One at a Time, or a task shown only for a subtask
/// that matches a filter. `hasSubtasks` is whether the list has subtasks to show under it, when it
/// says: nil for a list that doesn't.
public struct ListRow: Identifiable {
    public let item: Item
    public let depth: Int
    public let under: Item?
    public let isDimmed: Bool
    public let hasSubtasks: Bool?

    public init(item: Item, depth: Int = 0, under: Item? = nil, isDimmed: Bool = false, hasSubtasks: Bool? = nil) {
        self.item = item
        self.depth = depth
        self.under = under
        self.isDimmed = isDimmed
        self.hasSubtasks = hasSubtasks
    }

    /// Whether the row it's under is its own task's, so its Project tag would only repeat it.
    public var isUnderParent: Bool { under.map { $0.id == item.parent?.id } ?? false }

    public var isSubItem: Bool { depth > 0 }
    public var id: UUID { item.id }
}

extension ListRow {
    /// A list's rows by part, with rows just put under `task` shown nested under it: each of
    /// `moved` that's under the task now is taken from wherever it is, with what's nested under it,
    /// and nested under the task's first row, after what's under it already, unless it's in that
    /// row's part already. The parts stay as they
    /// are, in their order, and a moved row that's no longer under the task, as after an undo, stays
    /// where it is. Nothing changes when the task has no row.
    public static func nesting(_ sections: [[ListRow]], under task: UUID, moved: Set<UUID>) -> [[ListRow]] {
        guard let target = sections.firstIndex(where: { $0.contains { $0.id == task } }) else { return sections }
        func isMoving(_ row: ListRow, in section: Int) -> Bool {
            moved.contains(row.id) && row.item.parent?.id == task && !(section == target && row.under?.id == task)
        }
        var result = sections
        var blocks: [[ListRow]] = []
        var taken = Set<UUID>()
        for index in result.indices {
            let rows = result[index]
            var kept: [ListRow] = []
            var position = 0
            while position < rows.count {
                let row = rows[position]
                guard isMoving(row, in: index) else {
                    kept.append(row)
                    position += 1
                    continue
                }
                var end = position + 1
                while end < rows.count, rows[end].depth > row.depth { end += 1 }
                if taken.insert(row.id).inserted { blocks.append(Array(rows[position..<end])) }
                position = end
            }
            result[index] = kept
        }
        let present = Set(result[target].map(\.id))
        blocks.removeAll { present.contains($0[0].id) }
        guard !blocks.isEmpty, let at = result[target].firstIndex(where: { $0.id == task }) else { return result }
        let taskRow = result[target][at]
        var end = at + 1
        while end < result[target].count, result[target][end].depth > taskRow.depth { end += 1 }
        let nested = blocks.flatMap { block in
            let shift = taskRow.depth + 1 - block[0].depth
            return block.enumerated().map { offset, row in
                ListRow(
                    item: row.item, depth: row.depth + shift, under: offset == 0 ? taskRow.item : row.under, isDimmed: row.isDimmed,
                    hasSubtasks: row.hasSubtasks)
            }
        }
        result[target].insert(contentsOf: nested, at: end)
        return result
    }
}

extension ListRow: Equatable {
    /// Rows are equal when they show the same item at the same place, dimmed or not, with
    /// subtasks to show or not.
    public static func == (a: ListRow, b: ListRow) -> Bool {
        a.item.id == b.item.id && a.depth == b.depth && a.under?.id == b.under?.id && a.isDimmed == b.isDimmed
            && a.hasSubtasks == b.hasSubtasks
    }
}

extension Item {
    /// The order of a list: the order items were put in, with the newest first among those never
    /// moved.
    public static func inListOrder(_ a: Item, _ b: Item) -> Bool {
        a.sortOrder != b.sortOrder ? a.sortOrder < b.sortOrder : a.createdAt > b.createdAt
    }
}

extension ListRow {
    /// The item that rows dropped before `rows[index]`, or at the end when `index` is the count,
    /// go before among the list's items: the next row that isn't a sub-item. Nil for the end.
    public static func nextItem(in rows: [ListRow], at index: Int) -> Item? {
        rows[index...].first { !$0.isSubItem }?.item
    }

    /// A list's items as rows. `items` are those in the list by their own details. One whose task,
    /// or a task above that, is among them is left to that task: nested under it when
    /// `subtasks.nests`, and otherwise not shown, since its task's row shows its progress. Of the
    /// rest, a subtask shows at the top only when `subtasks.standsAlone`. With `subtasks.nests`,
    /// each row has every subtask of its item nested under it, in their order, open or done since
    /// `subtasks.doneSince`, at every level, whatever list they're in, except those in the trash,
    /// hidden until a later day unless `subtasks.showsHidden`, or not admitted by
    /// `subtasks.admits`. Each row says whether there are any of those to show under it, folded or
    /// not. Only the rows at the top that `keepingTop` admits are kept.
    public static func rows(_ items: [Item], subtasks: SubtaskRows, keepingTop: (Item) -> Bool = { _ in true }) -> [ListRow] {
        if subtasks.isFlat {
            return items.filter(keepingTop).map { ListRow(item: $0, isDimmed: subtasks.dimsTop($0) || $0.waitsItsTurn) }
        }
        let ids = Set(items.map(\.id))
        let top = items.filter { item in
            !item.ancestors.contains { ids.contains($0.id) }
                && (item.parent == nil || subtasks.standsAlone)
        }
        func subtasksToShow(of item: Item) -> [Item] {
            (item.children ?? [])
                .filter {
                    !$0.isTrashed && $0.isCurrent(doneSince: subtasks.doneSince)
                        && (subtasks.showsHidden || !$0.isHidden(today: subtasks.today)) && subtasks.admits($0)
                }
                .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        }
        /// `waits` for a subtask after the first open one of a task that's One at a Time, and for
        /// everything under it.
        func rows(_ item: Item, under parent: Item?, depth: Int, isDimmed: Bool, waits: Bool) -> [ListRow] {
            let toShow = subtasksToShow(of: item)
            let row = ListRow(item: item, depth: depth, under: parent, isDimmed: isDimmed || waits, hasSubtasks: !toShow.isEmpty)
            let under = subtasks.opensTask?(item) ?? subtasks.nests ? toShow : []
            let next = item.isSequential ? under.first { $0.status == .open }?.id : nil
            return [row]
                + under.flatMap { subtask in
                    let waiting = waits || (next != nil && subtask.status == .open && subtask.id != next)
                    return rows(subtask, under: item, depth: depth + 1, isDimmed: false, waits: waiting)
                }
        }
        return top.filter(keepingTop).flatMap { rows($0, under: nil, depth: 0, isDimmed: subtasks.dimsTop($0), waits: false) }
    }
}

/// How a list shows subtasks: whether every task's are nested under it (Show Subtasks), whether a
/// subtask in the list whose task isn't shows on its own, since when a done one stays (the day's
/// start, or `.distantPast` for every done one), and, for a filtered list, which subtasks nest and
/// which tasks at the top are dimmed.
public struct SubtaskRows {
    public var nests: Bool
    public var standsAlone: Bool
    /// Every item a row of its own, none nested under another, each subtask naming its task in
    /// its tags.
    public var isFlat = false
    /// Whether a task has its subtasks nested under it, one task at a time; when it's not given,
    /// every task does with `nests`, and none without.
    public var opensTask: ((Item) -> Bool)?
    public var today: LocalDate
    public var doneSince: Date
    public var showsHidden: Bool
    public var admits: (Item) -> Bool
    public var dimsTop: (Item) -> Bool

    public init(
        nests: Bool, standsAlone: Bool, today: LocalDate, doneSince: Date, showsHidden: Bool = false,
        admits: @escaping (Item) -> Bool = { _ in true }, dimsTop: @escaping (Item) -> Bool = { _ in false }
    ) {
        self.nests = nests
        self.standsAlone = standsAlone
        self.today = today
        self.doneSince = doneSince
        self.showsHidden = showsHidden
        self.admits = admits
        self.dimsTop = dimsTop
    }

    /// Every item a row of its own, as `isFlat`.
    public static func flat(today: LocalDate, doneSince: Date) -> SubtaskRows {
        var rows = SubtaskRows(nests: false, standsAlone: true, today: today, doneSince: doneSince)
        rows.isFlat = true
        return rows
    }

    /// These rules narrowed by `filter`: of the subtasks nested, only those it admits or that have
    /// one under them it admits, with a task at the top it doesn't admit itself dimmed.
    public func narrowed(by filter: ActionsFilter) -> SubtaskRows {
        guard !filter.isEmpty else { return self }
        var rows = self
        let (admitted, dimmed, today) = (admits, dimsTop, today)
        rows.admits = { admitted($0) && filter.admitsWithin($0, today: today) }
        rows.dimsTop = { dimmed($0) || !filter.admits($0, today: today) }
        return rows
    }
}

extension ListRow {
    /// `items`' rows as `rows(_:subtasks:keepingTop:)` makes them, narrowed by `filter`: those at
    /// the top it admits, or, while subtasks nest, that have a subtask it admits, with their
    /// subtasks narrowed by it too (`SubtaskRows.narrowed(by:)`).
    public static func rows(
        _ items: [Item], subtasks: SubtaskRows, filter: ActionsFilter, keepingTop: (Item) -> Bool = { _ in true }
    ) -> [ListRow] {
        let today = subtasks.today
        let admits: (Item) -> Bool = subtasks.nests ? { filter.admitsWithin($0, today: today) } : { filter.admits($0, today: today) }
        return rows(items, subtasks: subtasks.narrowed(by: filter)) { keepingTop($0) && admits($0) }
    }
}

extension Item {
    /// How many of its sub-items are done, of how many, leaving out those in the trash or
    /// dropped. Nil when it has none.
    public var subItemCount: (done: Int, total: Int)? {
        let subItems = (children ?? []).filter { !$0.isTrashed && $0.status != .dropped }
        guard !subItems.isEmpty else { return nil }
        return (subItems.count { $0.status == .done }, subItems.count)
    }
}

extension Item {
    /// Numbers `items` in their order, setting `modifiedAt` on those whose place changes.
    public static func putInOrder(_ items: [Item], at now: Date = .now) {
        for (index, item) in items.enumerated() where item.sortOrder != Double(index) {
            item.sortOrder = Double(index)
            item.modifiedAt = now
        }
    }
}

extension Area {
    /// `values` grouped by their area, in the areas' order with no area last, each group in the
    /// order `values` has it.
    static func group<T>(_ values: [T], by area: (T) -> Area?) -> [(area: Area?, values: [T])] {
        var byArea: [UUID: (area: Area, values: [T])] = [:]
        var none: [T] = []
        for value in values {
            if let area = area(value) {
                byArea[area.id, default: (area, [])].values.append(value)
            } else {
                none.append(value)
            }
        }
        let groups: [(area: Area?, values: [T])] = byArea.values
            .sorted { ($0.area.sortOrder, $0.area.name, $0.area.id.uuidString) < ($1.area.sortOrder, $1.area.name, $1.area.id.uuidString) }
            .map { ($0.area, $0.values) }
        return none.isEmpty ? groups : groups + [(nil, none)]
    }
}
