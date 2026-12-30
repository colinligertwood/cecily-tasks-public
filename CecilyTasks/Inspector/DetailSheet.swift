import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A dialog for the list `items` are in, or a detail of theirs chosen from a list: its choices, a
/// field that names a new area, context or person, and the button that makes the change, for every
/// item, as one step that can be undone. Nothing changes before then.
struct DetailSheet: View {
    let request: DetailRequest
    let items: [Item]
    private let choices: Choices
    @Environment(AppModel.self) private var model
    private let dismiss = CloseEditor()
    @State private var picks: ChoicePicks
    /// The row the arrow keys are on, where several choices can be ticked.
    @State private var row: Int?
    @State private var name = ""
    @FocusState private var focus: Focus?

    private enum Focus { case list, name }

    init(request: DetailRequest, items: [Item], model: AppModel) {
        self.request = request
        self.items = items
        let choices =
            switch request {
            case .field(let field): DetailChoices.choices(for: field, of: items, model: model) { _ in } ?? Choices([])
            default: DetailChoices.list(of: items, model: model)
            }
        self.choices = choices
        _picks = State(initialValue: ChoicePicks(choices))
    }

    /// Whether `request` is chosen here, rather than edited in a popover on its row.
    static func chooses(_ request: DetailRequest) -> Bool {
        switch request {
        case .title: false
        case .list: true
        case .field(let field): !DetailEditor.edits(field)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text(KeyCommand.opening(request)?.name ?? field?.placeholder ?? "")
                    .font(.text(.heading))
                Spacer()
                if items.count > 1 {
                    Text("\(items.count) Items")
                        .font(.text(.detail))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if !choices.choices.isEmpty {
                list
            } else if let note = choices.note {
                Text(note)
                    .foregroundStyle(.secondary)
            }
            if !newTitle.isEmpty {
                TextField(newTitle, text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .name)
                    .onChange(of: name) { if !choices.takesSeveral, !trimmedName.isEmpty { picks.clear() } }
            }
            SheetButtons(
                title: request == .list ? "Move" : "Save", isDisabled: picks.changed.isEmpty && trimmedName.isEmpty, dont: { dismiss() },
                confirm: save)
        }
        .padding(Spacing.wide)
        .frame(width: 320)
        .onAppear { focus = choices.choices.isEmpty ? .name : .list }
    }

    /// The choices, as tall as they need up to ten rows. One is picked by selecting its row; where
    /// several can be, each has a checkbox, which Space ticks on the selected row.
    private var list: some View {
        ScrollViewReader { proxy in
            List(selection: choices.takesSeveral ? $row : picked) {
                ForEach(choices.choices.indices, id: \.self) { index in
                    let name = choices.choices[index].name
                    Group {
                        if choices.takesSeveral {
                            Toggle(isOn: isOn(index)) {
                                Text(name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.checkbox)
                        } else {
                            Text(name).lineLimit(1)
                        }
                    }
                    .typeSelectEquivalent(Text(name))
                }
            }
            .listStyle(.bordered)
            .environment(\.defaultMinListRowHeight, Self.rowHeight)
            .frame(height: CGFloat(min(max(choices.choices.count, 3), 10)) * Self.rowHeight + Spacing.small)
            .focused($focus, equals: .list)
            .onKeyPress(.space) {
                guard choices.takesSeveral, let row else { return .ignored }
                picks.toggle(row)
                return .handled
            }
            .onAppear {
                row = choices.takesSeveral ? 0 : nil
                if let first = picks.on.min() { proxy.scrollTo(first) }
            }
        }
    }

    private static let rowHeight: CGFloat = 24

    private var picked: Binding<Int?> {
        Binding(
            get: { picks.on.first },
            set: { index in
                guard let index else { return }
                picks.pick(index)
                name = ""
            })
    }

    private func isOn(_ index: Int) -> Binding<Bool> {
        Binding(get: { picks.on.contains(index) }, set: { _ in picks.toggle(index) })
    }

    private var field: ItemField? {
        if case .field(let field) = request { field } else { nil }
    }

    private var newTitle: String { field?.newTitle.replacing("…", with: "") ?? "" }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Closes the dialog, then makes the change, so another sheet a move asks for has the window to
    /// itself.
    private func save() {
        let changes = picks.changed.map { choices.choices[$0].choose }
        let name = trimmedName
        guard !changes.isEmpty || !name.isEmpty else { return }
        dismiss { [model, items, field] in
            guard let field else {
                for change in changes { change() }
                return
            }
            model.grouping(named: field.undoName) {
                for change in changes { change() }
                if !name.isEmpty { model.give(field, named: name, to: items) }
            }
        }
    }
}

/// Which of some choices are picked in a dialog, by their place, before it's saved: any number of
/// them, or one in place of another.
struct ChoicePicks: Equatable {
    private let start: Set<Int>
    private let takesSeveral: Bool
    private(set) var on: Set<Int>

    init(_ choices: Choices) {
        start = Set(choices.choices.indices.filter { choices.choices[$0].isOn })
        takesSeveral = choices.takesSeveral
        on = start
    }

    mutating func toggle(_ index: Int) { on.formSymmetricDifference([index]) }
    mutating func pick(_ index: Int) { on = [index] }
    mutating func clear() { on = [] }

    /// The choices to make, in order: those ticked or unticked, or the one picked in place of
    /// another.
    var changed: [Int] {
        (takesSeveral ? on.symmetricDifference(start) : on.subtracting(start)).sorted()
    }
}
