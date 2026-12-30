import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A new item for the Inbox, or with `task`, a new subtask at the end of its subtasks, laid out
/// as an open item is on the Mac: its title and its notes. Nothing is made until it's added.
struct PhoneNewItemView: View {
    var task: Item?

    private enum Field: Hashable {
        case title
        case notes
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(PhoneUndo.self) private var undo
    @State private var title = ""
    @State private var notes = ""
    @State private var problem: String?
    @FocusState private var focus: Field?

    var body: some View {
        NavigationStack {
            List {
                TextField("Title", text: $title, axis: .vertical)
                    .font(.role(.title))
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onChange(of: title) { _, typed in
                        guard typed.contains("\n") else { return }
                        title = typed.replacing("\n", with: "")
                        focus = .notes
                    }
                    .listRowSeparator(.hidden)
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(4...)
                    .focused($focus, equals: .notes)
                    .listRowSeparator(.hidden)
                if let problem {
                    Text(problem).foregroundStyle(.problem)
                }
            }
            .listStyle(.plain)
            .navigationTitle(task == nil ? "New Item" : "New Subtask")
            .navigationSubtitle(task?.displayTitle ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(SheetWords.discard, role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(task == nil ? "Add to Inbox" : "Add Subtask", action: add)
                        .disabled(trimmed(title).isEmpty)
                }
            }
            .onAppear { focus = .title }
        }
        .interactiveDismissDisabled(!trimmed(title).isEmpty || !notes.isEmpty)
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func add() {
        if let task {
            addSubtask(of: task)
            return
        }
        let item = NewRecord.item(in: .inbox, in: context)
        item.title = trimmed(title)
        item.body = notes
        item.source = .quickAdd
        item.modifiedAt = item.createdAt
        do {
            try context.save()
            undo.record(
                [Clarifier.Undo([item], made: [item.recordID], title: item.title)], named: "New Item", saying: "Added to the Inbox", in: context)
            dismiss()
        } catch {
            context.rollback()
            problem = "Couldn't add it: \(error.localizedDescription)"
        }
    }

    /// Makes the subtask at the end of `task`'s, with its notes, as one step that can be undone.
    private func addSubtask(of task: Item) {
        guard var draft = NewItemDraft.subtask(of: task) else {
            problem = "This task can't have more subtasks."
            return
        }
        draft.title = title
        guard let (item, step) = draft.make(in: context) else {
            problem = "This task can't have more subtasks."
            return
        }
        item.body = notes
        item.modifiedAt = item.createdAt
        do {
            try context.save()
            undo.record([step], named: "New Subtask", saying: "Subtask added", in: context)
            dismiss()
        } catch {
            context.rollback()
            problem = "Couldn't add it: \(error.localizedDescription)"
        }
    }
}
