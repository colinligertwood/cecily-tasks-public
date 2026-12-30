import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Clear Done Items…: how long ago items were done for them to go, a year to start with, a line
/// saying they can be restored, or that none were found, and Cancel and a button naming
/// how many it moves to the Trash, as one step that can be undone.
/// Each takes its subtasks with it. How long ago counts back from the start of the app's today.
/// The items are read from the store as it opens and as the choice changes.
struct ClearDoneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var age = DoneAge.year
    @State private var taken: [Item] = []
    @State private var count = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("Clear Done Items")
                .font(.text(.heading))
            Form {
                Picker("Done", selection: $age) {
                    ForEach(DoneAge.allCases) { age in
                        Text(age.name).tag(age)
                    }
                }
                Text(count == 0 ? "No done items found." : "They can be restored from the Trash for 30 days.")
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            SheetButtons(
                title: count == 1 ? "Move 1 Item to the Trash" : "Move \(count) Items to the Trash", isDisabled: taken.isEmpty,
                dont: { dismiss() },
                confirm: {
                    model.file(taken, ClarifyOutcome(.trash))
                    dismiss()
                })
        }
        .padding(Spacing.wide)
        .frame(minWidth: 420, minHeight: 150)
        .onChange(of: age, initial: true) { choose() }
    }

    private func choose() {
        let done = FetchDescriptor<Item>(predicate: #Predicate { $0.statusRaw == "done" && $0.trashedAt == nil })
        taken = DoneCleanup.items((try? model.context.fetch(done)) ?? [], doneBefore: age.cutoff(from: model.day.start, in: .current))
        count = DoneCleanup.count(taken)
    }
}
