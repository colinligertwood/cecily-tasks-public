import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A sheet that names a new context or area, or someone to wait for, and gives it to every one of
/// `items`.
struct NewRecordSheet: View {
    let items: [Item]
    let field: ItemField
    @Environment(AppModel.self) private var model
    private let dismiss = CloseEditor()
    @State private var name = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(field.newTitle.replacing("…", with: ""))
                .font(.text(.heading))
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($isTyping)
                .onSubmit(add)
            SheetButtons(
                title: field.addTitle, isDisabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, dont: { dismiss() },
                confirm: add)
        }
        .padding(Spacing.wide)
        .frame(width: 320)
        .onAppear { isTyping = true }
    }

    private func add() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.give(field, named: name, to: items)
        dismiss()
    }
}
