import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// An item's details, by the Mac inspector's groups, each changed as it's chosen, as one step that
/// can be undone: the list it's in, Waiting asking who; the area, the task it's under and the
/// meetings to raise it at; its days; its contexts, time, energy and who it's for; who it's
/// waiting for and when to follow up. Its repeat and event are shown, not changed. A trashed
/// item's are shown as they'll be once it's back, and not changed.
struct PhoneItemInspector: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss
    @Environment(TasksDay.self) private var day
    @Query private var raisings: [Raising]

    init(item: Item) {
        self.item = item
        let id = item.id
        _raisings = Query(filter: #Predicate<Raising> { $0.item?.id == id })
    }

    var body: some View {
        let details = ItemDetails(showing: item, today: day.today)
        NavigationStack {
            Form {
                ForEach(ItemField.Group.allCases, id: \.self) { group in
                    let fields = group.fields.filter(item.inspectableFields.contains)
                    if !fields.isEmpty {
                        Section(group.name) {
                            if group == .belongs {
                                NavigationLink {
                                    PhoneListChoice(item: item)
                                } label: {
                                    LabeledContent {
                                        Text(item.list.listName)
                                    } label: {
                                        Label("List", systemImage: "tray.2")
                                    }
                                }
                                .disabled(item.isInTrash)
                            }
                            ForEach(fields, id: \.self) { field in
                                row(field, value: value(field, details))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// What the field is set to, or "None": for Raise At, the meetings the item's still to be
    /// raised at, from its raisings in the store.
    private func value(_ field: ItemField, _ details: ItemDetails) -> String {
        let tags = field == .raiseAt ? Raisings.meetings(stillToRaise: raisings).map(\.displayTitle) : details.tags(field).map(\.text)
        return tags.isEmpty ? "None" : tags.joined(separator: ", ")
    }

    @ViewBuilder
    private func row(_ field: ItemField, value: String) -> some View {
        let label = Label(field.placeholder, systemImage: field.symbol)
        switch field {
        case .scheduled, .due, .followUp, .hideUntil:
            PhoneDayRow(item: item, field: field)
                .disabled(item.isInTrash)
        case .repeats, .meeting:
            LabeledContent {
                Text(value)
            } label: {
                label
            }
        case .raiseAt:
            NavigationLink {
                PhoneRaiseAtList(item: item)
            } label: {
                LabeledContent {
                    Text(value)
                } label: {
                    label
                }
            }
            .disabled(item.isInTrash)
        default:
            NavigationLink {
                PhoneChoiceList(item: item, field: field)
            } label: {
                LabeledContent {
                    Text(value)
                } label: {
                    label
                }
            }
            .disabled(item.isInTrash)
        }
    }
}

/// A day of an item's: none, with Add Date, or the day in a date picker with Remove.
private struct PhoneDayRow: View {
    let item: Item
    let field: ItemField
    @Environment(\.modelContext) private var context
    @Environment(TasksDay.self) private var day
    @Environment(PhoneUndo.self) private var undo

    var body: some View {
        let set = item.day(field)
        LabeledContent {
            if let set {
                HStack(spacing: 8) {
                    DatePicker(
                        field.placeholder,
                        selection: Binding(get: { set.date(in: .current) }, set: { change(LocalDate($0, in: .current)) }),
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    Button("Remove Date", systemImage: "xmark.circle.fill") { change(nil) }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                }
            } else {
                Button("Add Date") { change(day.today) }
            }
        } label: {
            Label(field.placeholder, systemImage: field.symbol)
        }
    }

    private func change(_ chosen: LocalDate?) {
        undo.edit([item], named: field.undoName, in: context) { $0.setDay(chosen, for: field) }
    }
}

/// The choices for a detail chosen from a list, ticked while the item has them: one at a time,
/// which goes back once chosen, or several, for contexts and who it's for. New Area…, New
/// Context… or New Person… names one and gives it to the item. The choices are read from the store
/// as the page opens and after each change, never while it's drawn.
private struct PhoneChoiceList: View {
    let item: Item
    let field: ItemField
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PhoneUndo.self) private var undo
    @State private var isNaming = false
    @State private var name = ""
    @State private var options: [DetailOption] = []

    private var isSeveral: Bool { field == .contexts || field == .promisedTo }

    var body: some View {
        List {
            Section {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Button {
                        undo.edit([item], named: field.undoName, in: context, option.change)
                        if isSeveral { readOptions() } else { dismiss() }
                    } label: {
                        HStack {
                            Text(option.name).foregroundStyle(Color.primary)
                            Spacer()
                            if option.isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
            }
            if !field.newTitle.isEmpty {
                Section {
                    Button(field.newTitle) {
                        name = ""
                        isNaming = true
                    }
                }
            }
        }
        .navigationTitle(field.placeholder)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: readOptions)
        .alert(field.newTitle.replacing("…", with: ""), isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button(SheetWords.dont(field.addTitle), role: .cancel) {}
            Button(field.addTitle) { add() }
        }
    }

    /// Gives the item the area, context or person named, made if there's none by that name.
    private func add() {
        let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !named.isEmpty else { return }
        switch field {
        case .area:
            let step = NewRecord.area(named: named, for: [item], in: context)
            try? context.save()
            undo.record([step], named: field.undoName, in: context)
        case .contexts:
            let step = NewRecord.context(named: named, for: [item], in: context)
            try? context.save()
            undo.record([step], named: field.undoName, in: context)
        case .waitingFor:
            undo.edit([item], named: field.undoName, in: context) { $0.setWaitingFor(named) }
        case .promisedTo:
            undo.edit([item], named: field.undoName, in: context) { $0.setPromisedTo(named, true) }
        default:
            break
        }
        if isSeveral { readOptions() } else { dismiss() }
    }

    private func readOptions() {
        options = DetailOptions.options(for: field, of: [item], in: context) ?? []
    }
}

/// The meetings an item can be raised at, ticked while it's still to be raised there: tapping one
/// raises it there, or takes it off. The choices are read from the store as the page opens and
/// after each change, never while it's drawn.
struct PhoneRaiseAtList: View {
    let item: Item
    @Environment(\.modelContext) private var context
    @Environment(PhoneUndo.self) private var undo
    @State private var choices: [RaiseAtChoice] = []
    @State private var isRead = false

    var body: some View {
        List {
            if isRead, choices.isEmpty {
                Text("No Meetings")
                    .foregroundStyle(.secondary)
            }
            ForEach(choices) { choice in
                Button {
                    toggle(choice.meeting)
                } label: {
                    HStack {
                        Text(choice.meeting.displayTitle).foregroundStyle(Color.primary)
                        Spacer()
                        if choice.isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                }
            }
        }
        .navigationTitle(ItemField.raiseAt.placeholder)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: readChoices)
    }

    private func toggle(_ meeting: Item) {
        let step = Raisings.toggle(meeting, for: [item], in: context)
        try? context.save()
        undo.record([step], named: ItemField.raiseAt.undoName, in: context)
        readChoices()
    }

    private func readChoices() {
        choices = Raisings.choices(for: [item], in: context)
        isRead = true
    }
}

/// The list an item is in: Tasks, Waiting, Someday or Notes, by the lists' rules. Waiting
/// asks who, from the people already named, read as the page opens, or a new one, for an item that
/// can wait for someone (`Item.canWait`). Choosing one closes it.
struct PhoneListChoice: View {
    let item: Item
    var title = "List"
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(TasksDay.self) private var day
    @Environment(PhoneUndo.self) private var undo
    @State private var isNaming = false
    @State private var name = ""
    @State private var people: [String] = []

    var body: some View {
        List {
            Section {
                ForEach([Bucket.inbox, .action, .someday, .reference], id: \.self) { bucket in
                    Button {
                        move(to: bucket)
                    } label: {
                        choice(bucket.listName, isOn: item.list == bucket)
                    }
                }
            }
            if item.canWait {
                Section("Waiting For") {
                    ForEach(people, id: \.self) { person in
                        Button {
                            wait(for: person)
                        } label: {
                            choice(person, isOn: item.list == .waiting && item.waitingOn == person)
                        }
                    }
                    Button("New Person…") {
                        name = ""
                        isNaming = true
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { people = DetailOptions.people(in: context) }
        .alert("New Person", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button(SheetWords.dont("Add Person"), role: .cancel) {}
            Button("Add Person") {
                let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !named.isEmpty { wait(for: named) }
            }
        }
    }

    private func choice(_ name: String, isOn: Bool) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.primary)
            Spacer()
            if isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
    }

    private func move(to bucket: Bucket) {
        let filled = RequiredDetails.current(in: context).fillDefaults([item], into: bucket)
        let steps = Clarifier.move([item], to: bucket, today: day.today)
        try? context.save()
        undo.record(filled + steps, named: "Move to \(bucket.listName)", in: context)
        dismiss()
    }

    private func wait(for person: String) {
        guard item.canWait else { return }
        let filled = RequiredDetails.current(in: context).fillDefaults([item], into: .waiting)
        let step = Clarifier.file(item, ClarifyOutcome(.waiting(person: person, followUp: item.day(.followUp))), today: day.today)
        try? context.save()
        undo.record(filled + [step], named: ClarifyOutcome.Destination.waiting(person: person, followUp: nil).undoName, in: context)
        dismiss()
    }
}
