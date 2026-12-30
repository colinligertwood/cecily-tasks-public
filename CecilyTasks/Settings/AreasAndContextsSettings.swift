import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A part of Settings: the general settings, notifications, calendars, areas or contexts.
enum SettingsPane: String, Identifiable, CaseIterable {
    case general
    case notifications
    case calendars
    case areas
    case contexts

    /// The pane the Mac's Settings window shows.
    static let key = "settings-pane"

    var id: Self { self }

    /// Its name and symbol on its tab in the Settings window's toolbar.
    var tab: (name: String, symbol: String) {
        switch self {
        case .general: ("General", "gear")
        case .notifications: ("Notifications", "bell")
        case .calendars: ("Calendars", "calendar")
        case .areas: ("Areas", ItemField.area.symbol)
        case .contexts: ("Contexts", ItemField.contexts.symbol)
        }
    }
}

/// The areas, in their order: each renamed in place, put in order by dragging, and deleted after
/// asking, which keeps its projects and items with no area. On the Mac they're a list to fill in,
/// with + and − beneath it; + adds one with the cursor in its name.
struct AreasSettings: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Area.sortOrder) private var areas: [Area]
    @State private var deleting: Area?
    @State private var selection: UUID?
    @State private var naming: UUID?
    /// The row whose name has the cursor.
    @State private var editing: UUID?

    private static let footer = "Areas are the parts of your life and work that never end, such as Home, Health, or a job. Drag to put them in order."

    var body: some View {
        list
            .confirmationDialog(
                "Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Area", role: .destructive) {
                    if let area = deleting {
                        if model.area == area.id { model.area = nil }
                        if selection == area.id { selection = nil }
                        area.delete()
                        model.save()
                    }
                    deleting = nil
                }
                Button(SheetWords.dont("Delete Area"), role: .cancel) { deleting = nil }
            } message: {
                Text("Its tasks and items stay, with no area.")
            }
    }

    private var list: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    FillInList(selection: selection, delete: deleteSelected) {
                        ForEach(Array(areas.enumerated()), id: \.element.id) { index, area in
                            HStack(spacing: Spacing.small) {
                                DoneTypingField(
                                    "Name", text: area.name, focusRequest: SettingsRows.request($naming, area.id),
                                    focusChanged: { focused in focus(area.id, focused) }
                                ) { name in model.edit(area) { $0.setName(name) } }
                                SettingsRows.handle(area.id)
                            }
                            .fillInRow(area.id, isSelected: selection == area.id, alternate: index % 2 == 1) { selection = area.id }
                            .dropDestination(for: String.self) { ids, _ in move(ids, to: index) }
                            .contextMenu {
                                if editing == area.id {
                                    TextEditingMenu()
                                    Divider()
                                }
                                Button("Delete…", role: .destructive) { deleting = area }
                            }
                        }
                    }
                    .frame(minWidth: Spacing.fillInList.width, minHeight: Spacing.fillInList.height)
                    ListBar(
                        addHelp: "Add an area", add: add, removeHelp: "Delete the selected area",
                        canRemove: areas.contains { $0.id == selection }, remove: deleteSelected)
                }
            } footer: {
                SettingsRows.footer(Self.footer)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        guard let area = NewRecord.area(named: "New Area", in: model.context) else { return }
        model.save()
        selection = area.id
        naming = area.id
    }

    private func focus(_ id: UUID, _ focused: Bool) {
        if focused {
            selection = id
            editing = id
        } else if editing == id {
            editing = nil
        }
    }

    private func deleteSelected() {
        deleting = areas.first { $0.id == selection }
    }

    private func move(_ ids: [String], to index: Int) {
        guard let ordered = SettingsRows.moving(ids, to: index, in: areas, id: \.id) else { return }
        Area.putInOrder(ordered)
        model.save()
    }
}

/// The contexts, in their order: each renamed in place and put in order by dragging. Built-in ones
/// can be hidden; the others deleted after asking, which takes them off their items. On the Mac
/// they're a list to fill in, with + and − beneath it; + adds one with the cursor in its name.
struct ContextsSettings: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Context.sortOrder) private var contexts: [Context]
    @State private var deleting: Context?
    @State private var selection: UUID?
    @State private var naming: UUID?
    /// The row whose name has the cursor.
    @State private var editing: UUID?

    private static let footer =
        "Where or with what a task can be done. Built-in contexts can be hidden but not deleted. Drag to put them in order."

    var body: some View {
        list
            .confirmationDialog(
                "Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Context", role: .destructive) {
                    if selection == deleting?.id { selection = nil }
                    deleting?.delete()
                    model.save()
                    deleting = nil
                }
                Button(SheetWords.dont("Delete Context"), role: .cancel) { deleting = nil }
            } message: {
                Text("It's taken off the tasks that have it.")
            }
    }

    private func symbol(_ context: Context) -> some View {
        Image(systemName: context.symbol.isEmpty ? ItemField.contexts.symbol : context.symbol)
            .foregroundStyle(.secondary)
            .frame(width: Spacing.wide)
    }

    private func shown(_ context: Context) -> Binding<Bool> {
        Binding(get: { !context.isHidden }, set: { shown in model.edit(context) { $0.setHidden(!shown) } })
    }

    private var list: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    FillInList(selection: selection, delete: deleteSelected) {
                        ForEach(Array(contexts.enumerated()), id: \.element.id) { index, context in
                            HStack(spacing: Spacing.small) {
                                symbol(context)
                                DoneTypingField(
                                    "Name", text: context.name, focusRequest: SettingsRows.request($naming, context.id),
                                    focusChanged: { focused in focus(context.id, focused) }
                                ) { name in model.edit(context) { $0.setName(name) } }
                                if context.isBuiltIn {
                                    Toggle("Shown", isOn: shown(context))
                                        .help("Show this context in menus and in Tasks")
                                }
                                SettingsRows.handle(context.id)
                            }
                            .fillInRow(context.id, isSelected: selection == context.id, alternate: index % 2 == 1) { selection = context.id }
                            .dropDestination(for: String.self) { ids, _ in move(ids, to: index) }
                            .contextMenu {
                                if editing == context.id {
                                    TextEditingMenu()
                                }
                                if !context.isBuiltIn {
                                    if editing == context.id { Divider() }
                                    Button("Delete…", role: .destructive) { deleting = context }
                                }
                            }
                        }
                    }
                    .frame(minWidth: Spacing.fillInList.width, minHeight: Spacing.fillInList.height)
                    ListBar(
                        addHelp: "Add a context", add: add, removeHelp: "Delete the selected context",
                        canRemove: contexts.contains { $0.id == selection && !$0.isBuiltIn }, remove: deleteSelected)
                }
            } footer: {
                SettingsRows.footer(Self.footer)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        guard let context = NewRecord.context(named: "New Context", in: model.context) else { return }
        model.save()
        selection = context.id
        naming = context.id
    }

    private func focus(_ id: UUID, _ focused: Bool) {
        if focused {
            selection = id
            editing = id
        } else if editing == id {
            editing = nil
        }
    }

    private func deleteSelected() {
        deleting = contexts.first { $0.id == selection && !$0.isBuiltIn }
    }

    private func move(_ ids: [String], to index: Int) {
        guard let ordered = SettingsRows.moving(ids, to: index, in: contexts, id: \.id) else { return }
        Context.putInOrder(ordered)
        model.save()
    }
}

/// What the Mac's lists of areas and contexts share.
private enum SettingsRows {
    /// Asks for the cursor in the row `id` while `naming` is it, and lets go once it's there.
    static func request(_ naming: Binding<UUID?>, _ id: UUID) -> Binding<Bool> {
        Binding(get: { naming.wrappedValue == id }, set: { if !$0, naming.wrappedValue == id { naming.wrappedValue = nil } })
    }

    /// The handle a row is dragged by to put it in order, carrying the row's ID.
    static func handle(_ id: UUID) -> some View {
        Image(systemName: "line.3.horizontal")
            .foregroundStyle(.tertiary)
            .frame(width: Spacing.wide)
            .contentShape(Rectangle())
            .draggable(id.uuidString)
            .help("Drag to put in order")
    }

    static func footer(_ text: String) -> some View {
        Text(text)
            .font(.text(.detail))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `records` with the one dragged, by its ID in `ids`, moved to `index`; nil when it isn't one of them.
    static func moving<Record>(_ ids: [String], to index: Int, in records: [Record], id: (Record) -> UUID) -> [Record]? {
        guard let dragged = ids.first.flatMap(UUID.init(uuidString:)), let from = records.firstIndex(where: { id($0) == dragged }) else {
            return nil
        }
        var ordered = records
        ordered.insert(ordered.remove(at: from), at: index)
        return ordered
    }
}
