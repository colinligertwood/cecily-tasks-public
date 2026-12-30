import CecilyKit
import SwiftUI
import TasksCore

/// A meeting's lists: what's to be raised there, then the tasks that came out of it.
struct MeetingLists: View {
    let meeting: Item
    let maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToRaiseSection(meeting: meeting, maxHeight: maxHeight)
            MeetingTasksSection(meeting: meeting, maxHeight: maxHeight)
        }
    }
}

/// What a meeting's To Raise list shows.
struct ToRaiseList {
    var rows: [ToRaiseRow] = []
    /// The rows as an item table takes them: each thing to raise, with its subtasks nested under it
    /// while its arrow has them open, as in a list, leaving out any that's to be raised here itself.
    var listRows: [ListRow] = []

    init() {}

    /// Rows held after they're ticked (`AppModel.hold`) stay until the hold ends.
    init(_ meeting: Item, model: AppModel) {
        rows = ToRaise.rows(
            meeting.raisingsHere ?? [], today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden,
            keeping: model.hold?.rows ?? [])
        let raised = Set(rows.map(\.item.id))
        let subtasks = model.subtaskRows(standsAlone: true)
        listRows = rows.flatMap { row in
            let nested = ListRow.rows([row.item], subtasks: subtasks).dropFirst()
            var kept: [ListRow] = [ListRow(item: row.item, isDimmed: row.isDimmed)]
            var skippingBelow: Int?
            for subtask in nested {
                if let depth = skippingBelow, subtask.depth > depth { continue }
                skippingBelow = raised.contains(subtask.id) ? subtask.depth : nil
                if skippingBelow == nil { kept.append(subtask) }
            }
            return kept
        }
    }

    /// What each row shows at the meeting with `id`: a thing to raise with whether it's been raised
    /// there, and a subtask under one as in any list.
    func sources(at id: UUID) -> [RowSource] {
        let isRaised = Dictionary(rows.map { ($0.item.id, $0.isRaised) }, uniquingKeysWith: { first, _ in first })
        return listRows.map { row in
            row.isSubItem ? RowSource(row: row) : RowSource(row: row, listMeeting: id, raised: isRaised[row.id])
        }
    }
}

/// A meeting's To Raise list, in the open event and in its note. A line heads it: "To Raise" and how
/// many there are still to raise; it folds away to just that line, and
/// whether it's folded is kept for each meeting on the device. The list is as a task's subtasks are: an
/// item table, as tall as its rows up to `maxHeight`, whose rows are selected for the inspector and
/// opened in a window of their own. A row's circle marks its item done, as in any list, and its
/// bubble, or Mark as Raised in its menu, marks it raised at this meeting alone. While Show Done is
/// off, a row ticked either way stays until another row here or in the list is selected; choosing
/// another row here lets go only of rows held here. Rows are
/// dragged to put them in another order, and rows dropped in from a list are raised here.
struct ToRaiseSection: View {
    let meeting: Item
    let maxHeight: CGFloat

    var body: some View {
        ToRaiseContent(meeting: meeting, maxHeight: maxHeight)
            .id(meeting.id)
    }
}

private struct ToRaiseContent: View {
    let meeting: Item
    let maxHeight: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    /// The ids of the meetings whose lists are folded, joined by spaces.
    @AppStorage("folded-to-raise") private var foldedIDs = ""
    @State private var rowsHeight: CGFloat = 0
    @State private var feed = ListFeed(ToRaiseList())

    private var isFolded: Bool {
        feed.rows.rows.isEmpty || foldedIDs.split(separator: " ").contains(Substring(meeting.id.uuidString))
    }

    var body: some View {
        let list = feed.rows
        let rows = list.listRows
        VStack(alignment: .leading, spacing: 0) {
            header(stillToRaise: list.rows.count { !$0.isRaised && !$0.item.isDone }, hasRows: !rows.isEmpty)
            if !isFolded {
                ItemTable(
                    sections: [ItemTableSection(id: "to-raise", rows: rows, content: content)], values: feed.values,
                    selection: selection, takesKeyboard: false,
                    fitsRows: { rowsHeight = $0 },
                    reorder: { drags, index, rows in model.place(drags, at: index, in: rows, meeting: meeting) },
                    raisesRows: true
                )
                .environment(
                    \.itemTableActions,
                    .forRows(
                        rows.map(\.item), order: rows.map(\.id), selection: selection, model: model,
                        listCommands: { [meeting] chosen in
                            RowMenuItem.raised(chosen, at: meeting, model: model) + RowMenuItem.doneAndTrash(chosen, model: model)
                        })
                )
                .frame(height: min(rowsHeight, maxHeight))
            }
        }
        .dropDestination(for: ItemsDrag.self) { drags, _ in model.raise(drags, at: meeting) }
        .dropConfiguration { _ in DropConfiguration(operation: .alias) }
        .feeding(feed) { [meeting] in
            let id = meeting.id
            feed.start(model: model, filter: #Predicate<Item> { $0.id == id }, shown: { $0.sources(at: id) }) { found, model in
                found.first.map { ToRaiseList($0, model: model) } ?? ToRaiseList()
            }
        }
        .onChange(of: path.openSubtasks) {
            if let hold = model.hold, hold.task == nil, !hold.rows.isDisjoint(with: rows.map(\.id)) { model.releaseHold() }
        }
        .onChange(of: rows.map(\.id)) { old, ids in
            guard feed.isLoaded, !path.openSubtasks.isDisjoint(with: old) else { return }
            let kept = model.keptSelection(path.openSubtasks, before: old, now: ids)
            if kept != path.openSubtasks { path.openSubtasks = kept }
        }
    }

    /// A row's bubble marks it raised here, or not; a subtask nested under one has none.
    private func content(_ row: ListRow) -> ItemRowContent {
        var content = ItemRowContent(row: row)
        guard !row.isSubItem else { return content }
        content.raise = { [item = row.item, meeting] in model.toggleRaised(item, at: meeting) }
        return content
    }

    private var selection: Binding<Set<UUID>> {
        Binding(get: { path.openSubtasks }, set: { path.openSubtasks = $0 })
    }

    private func header(stillToRaise: Int, hasRows: Bool) -> some View {
        FoldSectionHeader(
            title: "To Raise", folded: foldedBinding, canFold: hasRows,
            count: stillToRaise > 0 ? ("\(stillToRaise)", "\(stillToRaise) to raise") : nil
        ) {}
    }

    private var foldedBinding: Binding<Bool> {
        Binding(get: { isFolded }, set: { setFolded($0) })
    }

    private func setFolded(_ folded: Bool) {
        foldedIDs = FoldedParts.setting(meeting.id, folded: folded, in: foldedIDs)
    }
}
