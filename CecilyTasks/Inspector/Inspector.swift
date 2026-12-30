import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The inspector beside an open item or event in its window: the details of the subtasks selected
/// in the item, or else of the item or event itself, or a note that there's nothing when it's gone.
/// It fills its column, whatever its contents.
struct SelectionInspector: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    @Query private var items: [Item]

    var body: some View {
        let top = path.opened.last
        let openItem: UUID? = if case .item(let id) = top { id } else { nil }
        let openEvent: CalendarEvent? = if case .event(let event) = top { event } else { nil }
        let shown: Set<UUID> = path.openSubtasks.isEmpty ? openItem.map { [$0] } ?? [] : path.openSubtasks
        let selected = items.filter { shown.contains($0.id) }
        Group {
            if let event = openEvent, selected.isEmpty {
                EventInspector(event: event)
            } else if selected.isEmpty {
                EmptyList(.inspector, on: model.today, symbol: "info.circle").notAList()
            } else {
                DetailsForm(items: selected)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

/// The details of one or more items: every detail, wherever they are, under its group's heading,
/// showing their value when they share one and "Mixed" when they don't, and a change sets it on
/// every item. Who they're waiting for, and who they're for (one or several, as contexts are), are
/// chosen from the people items are waiting for or are for, or named with New Person…. One item also has its title, saved when it's done being typed, and on the Mac
/// an event item has Open in Calendar under its Event, which shows its event's next session in the
/// Calendar app. Notes are on the item's own page. A detail asked for in the window's inspector
/// (`WindowState.detailRequest`), from the keyboard or a menu, opens its editor, or puts the
/// cursor in the title. Every change is made as it's chosen, or when its field
/// is done being typed, as one step that can be undone.
private struct DetailsForm: View {
    let items: [Item]
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    @State private var editingDay: ItemField?
    /// The area, context or person being named, for every item, in a sheet.
    @State private var naming: ItemField?
    @State private var focusesTitle = false
    @State private var isChoosingList = false

    var body: some View {
        form
            .sheet(isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                if let naming { NewRecordSheet(items: items, field: naming) }
            }
            .onChange(of: path.detailRequest, initial: true) { _, request in
                guard let request else { return }
                path.detailRequest = nil
                switch request {
                case .title: focusesTitle = true
                case .list: isChoosingList = true
                case .field(let field): editingDay = field
                }
            }
    }

    private var form: some View {
        Form {
            if let item = single {
                Section {
                    DoneTypingField("Title", text: item.title, axis: .vertical, kind: .heading, focusRequest: $focusesTitle) { title in
                        model.edit([item], named: "Change Title") { $0.setTitle(title) }
                    }
                    .id(item.id)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(KeyCommand.title.chord.map { "Title, \(KeyCommand.label($0))" } ?? "Title")
                }
                if item.isTrashed {
                    Section {
                        LabeledContent {
                            Text(TrashList.destination(of: item).listName)
                        } label: {
                            Label("Trashed From", systemImage: "arrow.uturn.backward")
                                .labelStyle(DetailLabelStyle())
                        }
                    }
                }
            }
            details
        }
        .formStyle(.grouped)
    }

    /// Shows its editor in a popover while `field` is being edited.
    private func editing(_ field: ItemField) -> Binding<Bool> {
        Binding(get: { editingDay == field }, set: { if !$0 { editingDay = nil } })
    }

    @ViewBuilder private var details: some View {
        if single == nil {
            Section {
                Text("\(items.count) Items")
                    .font(.text(.heading))
                    .monospacedDigit()
            }
        }
        ForEach(ItemField.Group.allCases, id: \.self) { group in
            let shown = group.fields.filter(fields.contains)
            let showsList = group == .belongs && items.allSatisfy { !$0.isTrashed }
            if !shown.isEmpty || showsList {
                Section(group.name) {
                    if showsList {
                        listRow
                    }
                    ForEach(shown, id: \.self) { field in
                        formRow {
                            DetailLabel(name: field.placeholder, symbol: field.symbol, request: .field(field))
                        } value: {
                            control(field)
                        }
                        if field == .meeting, let link = single?.calendarEventID.flatMap(CalendarFeed.shared.calendarLink(ofSeries:)) {
                            OpenInCalendarButton(link: link)
                        }
                    }
                }
            }
        }
    }

    private var single: Item? { items.count == 1 ? items.first : nil }

    /// The list the items are in, which choosing another moves them to, as Move To does; their
    /// rows stay where they are until the selection changes.
    private var listRow: some View {
        formRow {
            DetailLabel(name: "List", symbol: "tray.2", request: .list)
        } value: {
            listButton
        }
    }

    /// A detail's row in the form: its label whole, then its value at the right, in the room that's
    /// left, which cuts itself short rather than going onto a line of its own.
    private func formRow(@ViewBuilder label: () -> some View, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: Spacing.small) {
            label()
            Spacer(minLength: Spacing.tight)
            value()
                .layoutPriority(-1)
        }
    }

    /// The list the items are in, as a button that offers the others.
    private var listButton: some View {
        let shared = Shared(items) { $0.list }
        return ValueButton(text(shared) { $0.title }) { isChoosingList = true }
            .choiceMenu(isPresented: $isChoosingList) { DetailChoices.list(of: items, model: model) }
    }

    private var fields: [ItemField] {
        ItemField.allCases.filter { field in
            (field != .meeting || single != nil) && items.allSatisfy { $0.inspectableFields.contains(field) }
        }
    }

    @ViewBuilder private func control(_ field: ItemField) -> some View {
        switch field {
        case .repeats:
            ValueButton(value(field)) { editingDay = field }
                .help(single?.repeatRule?.rule?.summary ?? "")
                .popover(isPresented: editing(field)) { editor(field) }
        default:
            if DetailEditor.edits(field) {
                ValueButton(value(field)) { editingDay = field }
                    .popover(isPresented: editing(field)) { editor(field) }
            } else {
                ValueButton(value(field)) { editingDay = field }
                    .choiceMenu(isPresented: editing(field)) {
                        DetailChoices.choices(for: field, of: items, model: model) { naming = $0 } ?? Choices([])
                    }
            }
        }
    }

    private func editor(_ field: ItemField) -> some View {
        DetailEditor(items: items, field: field)
    }

    /// The field's value on its button: the items', or that they have none or differ.
    private func value(_ field: ItemField) -> DetailValue {
        _ = model.raisingsRevision
        return switch field {
        case .due, .scheduled, .followUp, .hideUntil: text(Shared(items) { $0.day(field) }) { $0.map(CaptureDraft.format) }
        case .repeats: text(Shared(items) { $0.repeatRule.map { $0.rule?.label ?? "Repeats" } }) { $0 }
        case .meeting: text(Shared(items) { ItemDetails(showing: $0, today: model.today).tags(.meeting).first?.text }) { $0 }
        case .project: text(Shared(items) { $0.project?.title }) { $0 }
        case .fromMeeting: text(Shared(items) { $0.fromMeeting?.displayTitle }) { $0 }
        case .raiseAt: text(Shared(items) { $0.meetingsToRaiseAt.map(\.displayTitle) }) { $0.isEmpty ? nil : $0.joined(separator: ", ") }
        case .contexts: text(Shared(items) { ($0.contexts ?? []).map(\.name).sorted() }) { $0.isEmpty ? nil : $0.joined(separator: ", ") }
        case .area: text(Shared(items) { $0.area?.name }) { $0 }
        case .timeEstimate: text(Shared(items) { $0.timeEstimate }) { $0?.longName }
        case .energy: text(Shared(items) { $0.energy }) { $0?.name }
        case .waitingFor: text(Shared(items) { $0.waitingOn }) { $0 }
        case .promisedTo: text(Shared(items) { $0.promisedTo.sorted() }) { $0.isEmpty ? nil : $0.joined(separator: ", ") }
        }
    }

    /// `shared` described: the items' value as `describe` says it, none when it says nil, or mixed.
    private func text<Value>(_ shared: Shared<Value>?, _ describe: (Value) -> String?) -> DetailValue {
        switch shared {
        case .same(let value): describe(value).map(DetailValue.value) ?? .none
        case .mixed: .mixed
        case nil: .value("")
        }
    }
}

/// What a detail's button shows: the items' value, or that they have none, or that it differs
/// between them.
enum DetailValue {
    case value(String)
    case none
    case mixed

    var title: String {
        switch self {
        case .value(let text): text
        case .none: "None"
        case .mixed: "Mixed"
        }
    }
}

/// A detail's value as a button that opens its editor: on one line, cut short with "…" when it's
/// longer than there's room for, with the whole of it in its tooltip. None is a value like any
/// other; "Mixed", where the items differ, is in grey.
struct ValueButton: View {
    let value: DetailValue
    let action: () -> Void

    init(_ value: DetailValue, action: @escaping () -> Void) {
        self.value = value
        self.action = action
    }

    var body: some View {
        let isMixed = if case .mixed = value { true } else { false }
        Button(action: action) {
            Text(value.title)
                .foregroundStyle(isMixed ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .help(value.title)
    }
}

/// A detail's name with its symbol and, on the Mac while key hints are shown, the chord that opens
/// its editor, as menus show it: "Due ⇧⌘D", on one line.
private struct DetailLabel: View {
    let name: String
    let symbol: String
    let request: DetailRequest
    @AppStorage(KeyHints.key) private var showsKeyHints = true

    var body: some View {
        Label {
            HStack(spacing: Spacing.small) {
                Text(name)
                if showsKeyHints, let chord = KeyCommand.opening(request)?.chord {
                    Text(KeyCommand.label(chord))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        } icon: {
            Image(systemName: symbol)
        }
        .labelStyle(DetailLabelStyle())
        .lineLimit(1)
        .fixedSize()
    }
}
