import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Asks who items moving to Waiting are waiting for, suggesting the people items are already
/// waiting for, then moves them, once a name is given.
struct WaitingForSheet: View {
    let items: [Item]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(filter: WaitingList.waitingForSomeone) private var waiting: [Item]
    @State private var person = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(items.count == 1 ? "Move to Waiting" : "Move \(items.count) Items to Waiting")
                .font(.text(.heading))
            field
            SheetButtons(title: "Move to Waiting", isDisabled: isBlank, dont: { dismiss() }, confirm: move)
        }
        .padding(Spacing.wide)
        .frame(width: 320)
        .onAppear { isTyping = true }
    }

    @ViewBuilder private var field: some View {
        let typed = TextField("Waiting for", text: $person)
            .textFieldStyle(.roundedBorder)
            .focused($isTyping)
            .onSubmit(move)
        typed.textInputSuggestions(WaitingList.matches(person, among: WaitingList.people(waiting)), id: \.self) {
            Text($0).textInputCompletion($0)
        }
    }

    private var isBlank: Bool { person.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func move() {
        guard !isBlank else { return }
        model.moveToWaiting(items, for: person)
        dismiss()
    }
}
