import CecilyKit
import SwiftUI
import TasksCore

/// A meeting's Tasks, below To Raise in the open event and in its note: the tasks that came out
/// of it, wherever they are. A line heads it: "Tasks", how many aren't done, Show Done when some
/// done ones are left out, and a + for a new one, which starts in quick entry; it folds away to
/// just that line, and whether it's folded is kept for each meeting on the device. Its rows are
/// an item table, as tall as its rows up to `maxHeight`, selected for the inspector and opened in
/// a window of their own, as a task's subtasks are. A row doesn't name the meeting it's from.
struct MeetingTasksSection: View {
    let meeting: Item
    let maxHeight: CGFloat

    var body: some View {
        MeetingTasksContent(meeting: meeting, maxHeight: maxHeight)
            .id(meeting.id)
    }
}

private struct MeetingTasksContent: View {
    let meeting: Item
    let maxHeight: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    /// The ids of the meetings whose tasks are folded, joined by spaces.
    @AppStorage("folded-meeting-tasks") private var foldedIDs = ""
    @State private var rowsHeight: CGFloat = 0
    @State private var feed = ListFeed(SubItemList())

    private var isFolded: Bool {
        feed.rows.total == 0 || foldedIDs.split(separator: " ").contains(Substring(meeting.id.uuidString))
    }

    var body: some View {
        let list = feed.rows
        VStack(alignment: .leading, spacing: 0) {
            header(total: list.total, open: list.open, hasOlder: list.hasOlder)
            if !isFolded {
                ItemTable(
                    sections: [ItemTableSection(id: "meeting-tasks", rows: list.rows)], values: feed.values,
                    selection: selection, takesKeyboard: false,
                    fitsRows: { rowsHeight = $0 }
                )
                .environment(\.itemTableActions, .forRows(list.rows.map(\.item), order: list.rows.map(\.id), selection: selection, model: model))
                .frame(height: min(rowsHeight, maxHeight))
            }
        }
        .feeding(feed) { [meeting] in
            let id = meeting.id
            feed.start(
                model: model, filter: #Predicate<Item> { $0.fromMeeting?.id == id }, shown: { $0.rows.map { RowSource(row: $0, listMeeting: id) } }
            ) {
                SubItemList($0, order: .made, showsAllDone: $1.showsDoneSubtasks, doneSince: $1.doneSince)
            }
        }
        .onChange(of: list.rows.map(\.id)) { old, ids in
            guard feed.isLoaded, !path.openSubtasks.isDisjoint(with: old) else { return }
            let kept = model.keptSelection(path.openSubtasks, before: old, now: ids)
            if kept != path.openSubtasks { path.openSubtasks = kept }
        }
    }

    private var selection: Binding<Set<UUID>> {
        Binding(get: { path.openSubtasks }, set: { path.openSubtasks = $0 })
    }

    private func header(total: Int, open: Int, hasOlder: Bool) -> some View {
        FoldSectionHeader(
            title: "Tasks", folded: foldedBinding, canFold: total > 0,
            count: open > 0 ? (open.formatted(), "\(open.formatted()) not done") : nil
        ) {
            if hasOlder {
                @Bindable var model = model
                Toggle("Show Done", systemImage: "checkmark.circle", isOn: $model.showsDoneSubtasks)
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("\(model.showsDoneSubtasks ? "Hide" : "Show") \(model.showsDone ? "tasks done before today" : "done tasks")")
            }
            Button("New Task", systemImage: "plus") {
                setFolded(false)
                model.newTask(from: meeting)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("New Task")
        }
    }

    private var foldedBinding: Binding<Bool> {
        Binding(get: { isFolded }, set: { setFolded($0) })
    }

    private func setFolded(_ folded: Bool) {
        foldedIDs = FoldedParts.setting(meeting.id, folded: folded, in: foldedIDs)
    }
}

/// The Tasks heading of an event with no note linked, whose + makes the note and starts a new
/// task from it.
struct EventTasksHeading: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model

    var body: some View {
        FoldSectionHeader(title: "Tasks", folded: .constant(false), canFold: false) {
            Button("New Task", systemImage: "plus") { model.newTask(from: event) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("New Task")
        }
    }
}
