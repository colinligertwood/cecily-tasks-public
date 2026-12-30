import CecilyKit
import SwiftUI
import TasksCore

/// A task's subtasks in the open task, below its notes. A line heads it: "Subtasks", One at a Time, Show Done when some done ones are left out, and a +
/// for a new one; it folds away to just that line, and whether it's folded is kept for each task
/// on the device. Open, it lists the subtasks in their order, those done today struck through while
/// the lists show what's done (and the rest of the done ones, with Show Done), dragged to put them in another, in an item table, as a
/// list's rows are: clicking, ⌘-clicking or ⇧-clicking rows, or the arrow keys, select one or
/// several, for the inspector; Return, ⌘O or a double-click opens one in a window of its own, as
/// Space does, Delete moves them to the Trash, and their context menu is a list row's. The table leaves the keyboard with the notes as it
/// appears, and is as tall as its rows, up to `maxHeight`, scrolling beyond it. + makes a new one
/// in quick entry.
/// A note's are its sub-notes, headed "Sub-notes", counted in all, with New Note as its +, and
/// no One at a Time or Show Done.
struct SubtasksSection: View {
    let task: Item
    let maxHeight: CGFloat

    /// Another task's subtasks are another section, with a feed of their own.
    var body: some View {
        let isNote = !task.takesDone
        SubtasksContent(
            task: task, maxHeight: maxHeight, title: isNote ? "Sub-notes" : "Subtasks", newTitle: isNote ? "New Note" : "New Subtask",
            isNotes: isNote
        )
        .id(task.id)
    }
}

/// The section for one task. Its rows are selected as a list's are, one or several, and when a
/// command takes selected subtasks out, as Move to Trash does, the one after them is selected.
private struct SubtasksContent: View {
    let task: Item
    let maxHeight: CGFloat
    let title: String
    let newTitle: String
    let isNotes: Bool
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    /// The ids of the tasks whose subtasks are folded, joined by spaces.
    @AppStorage("folded-subtasks") private var foldedIDs = ""
    /// The height the rows need, which the list takes up to `maxHeight`.
    @State private var rowsHeight: CGFloat = 0
    /// The task's subtasks, worked out from the store outside the view.
    @State private var feed = ListFeed(SubItemList())

    private var isFolded: Bool {
        feed.rows.total == 0 || foldedIDs.split(separator: " ").contains(Substring(task.id.uuidString))
    }

    var body: some View {
        let list = feed.rows
        VStack(alignment: .leading, spacing: 0) {
            header(total: list.total, open: list.open, hasOlder: list.hasOlder)
            if !isFolded {
                ItemTable(
                    sections: [ItemTableSection(id: "subtasks", rows: list.rows)], values: feed.values,
                    selection: selection, project: task, takesKeyboard: false,
                    fitsRows: { rowsHeight = $0 }
                )
                .environment(\.itemTableActions, .forRows(list.rows.map(\.item), order: list.rows.map(\.id), selection: selection, model: model))
                .frame(height: min(rowsHeight, maxHeight))
            }
        }
        .dropDestination(for: ItemsDrag.self) { drags, _ in model.drop(drags, onto: task) }
        .feeding(feed) { [task] in
            let id = task.id
            feed.start(model: model, filter: #Predicate<Item> { $0.parent?.id == id }, shown: \.rows.sources) {
                SubItemList($0, under: task, order: .list, showsAllDone: $1.showsDoneSubtasks, doneSince: $1.doneSince)
            }
        }
        .onChange(of: list.rows.map(\.id)) { old, ids in
            guard feed.isLoaded, !path.openSubtasks.isDisjoint(with: old) else { return }
            let kept = model.keptSelection(path.openSubtasks, before: old, now: ids)
            if kept != path.openSubtasks { path.openSubtasks = kept }
        }
    }

    /// The subtasks selected, which the window's inspector shows.
    private var selection: Binding<Set<UUID>> {
        Binding(get: { path.openSubtasks }, set: { path.openSubtasks = $0 })
    }

    /// `open` subtasks not done, counted after the title, and `hasOlder` when there are done
    /// subtasks left out, or they're showing.
    private func header(total: Int, open: Int, hasOlder: Bool) -> some View {
        let count: (text: String, spoken: String)? =
            if isNotes, total > 0 {
                (total.formatted(), total == 1 ? "1 note" : "\(total.formatted()) notes")
            } else if !isNotes, open > 0 {
                (open.formatted(), "\(open.formatted()) not done")
            } else {
                nil
            }
        return FoldSectionHeader(title: title, folded: foldedBinding, canFold: total > 0, count: count) {
            if total > 1, !isNotes {
                Menu {
                    Toggle(
                        "One at a Time",
                        isOn: Binding(
                            get: { task.isSequential },
                            set: { on in model.edit([task], named: "Change One at a Time") { $0.setSequential(on) } }))
                } label: {
                    Label(task.isSequential ? "One at a Time" : "All at Once", systemImage: task.isSequential ? "list.number" : "list.bullet")
                        .font(.text(.detail))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help(task.isSequential ? "The subtasks after the first open one are dimmed" : "Every open subtask is ready to do")
            }
            if hasOlder, !isNotes {
                @Bindable var model = model
                Toggle("Show Done", systemImage: "checkmark.circle", isOn: $model.showsDoneSubtasks)
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("\(model.showsDoneSubtasks ? "Hide" : "Show") \(model.showsDone ? "subtasks done before today" : "done subtasks")")
            }
            Button(newTitle, systemImage: "plus") {
                setFolded(false)
                model.newSubItem(of: task)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(newTitle)
        }
    }

    private var foldedBinding: Binding<Bool> {
        Binding(get: { isFolded }, set: { setFolded($0) })
    }

    private func setFolded(_ folded: Bool) {
        foldedIDs = FoldedParts.setting(task.id, folded: folded, in: foldedIDs)
    }
}
