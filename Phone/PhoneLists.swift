import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A part of a list: its heading's lines, none for a part with no heading, and its rows, made for
/// `place`, where its tasks' arrows open their subtasks.
struct PhoneListPart: Identifiable {
    struct Line: Hashable {
        let name: String
        /// Whether it's under another line, as a task is under its area.
        var isSub = false
        /// Whether it names a day, drawn in the text's colour though it's under another line.
        var isDay = false
    }

    let id: String
    var place = ""
    var lines: [Line] = []
    let rows: [ListRow]
    var dropGroup: DropGroup?
}

/// A list's parts, or a line saying what goes there when it's empty. A row opens its item, and is
/// swiped as every list's are. The Trash's rows aren't dragged, and it has no title menu.
struct PhoneList<Toolbar: ToolbarContent>: View {
    let name: String
    let symbol: String
    /// What it says when it's empty.
    let empty: EmptyScreen
    var isTrash = false
    var dropsBetween = true
    let parts: [PhoneListPart]
    @ToolbarContentBuilder var toolbar: () -> Toolbar
    @Environment(TasksDay.self) private var day
    @State private var opened: UUID?

    var body: some View {
        PhoneItemTable(
            sections: parts.map {
                PhoneTableSection(
                    id: $0.id, place: $0.place, lines: $0.lines, entries: $0.rows.map(PhoneTableEntry.item), group: $0.dropGroup,
                    dropsBetween: dropsBetween, drags: !isTrash)
            }, open: { opened = $0 }
        )
        .overlay {
            if parts.isEmpty {
                let words = empty.words(on: day.today)
                PhoneEmptyList(title: words.title, symbol: symbol, description: words.line)
            }
        }
        .navigationTitle(name)
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationDestination(item: $opened) { PhoneItemView(id: $0) }
        .toolbar { toolbar() }
        .modifier(PhoneListMenu(isTrash: isTrash))
    }
}

/// A list's title menu, unless it's the Trash.
private struct PhoneListMenu: ViewModifier {
    let isTrash: Bool

    func body(content: Content) -> some View {
        if isTrash {
            content
        } else {
            content.phoneViewMenu()
        }
    }
}

/// Things someone else is doing, by who it's waiting for.
struct PhoneWaitingView: View {
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @Query(filter: WaitingList.items) private var items: [Item]

    var body: some View {
        let parts = WaitingList.groups(items, today: day.today, doneSince: choices.doneSince(in: day)).map {
            let place = "waiting/\($0.id)"
            return PhoneListPart(
                id: $0.id, place: place, lines: [.init(name: $0.person)],
                rows: choices.rows($0.items, standsAlone: true, in: day, place: place))
        }
        PhoneList(
            name: "Waiting", symbol: "hourglass", empty: .waiting,
            dropsBetween: false,
            parts: parts.filter { !$0.rows.isEmpty },
            toolbar: { ToolbarItemGroup {} }
        )
    }
}

/// What can be done now, by who it's for.
struct PhoneActionsView: View {
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @Query(filter: ActionsList.items)
    private var items: [Item]

    var body: some View {
        let parts = ActionsList.groups(items, by: .person, today: day.today, doneSince: choices.doneSince(in: day)).map {
            let place = "actions/\($0.id)"
            return PhoneListPart(
                id: $0.id, place: place, lines: Self.lines($0.heading), rows: choices.rows($0.items, standsAlone: false, in: day, place: place),
                dropGroup: $0.dropGroup)
        }
        PhoneList(
            name: "Tasks", symbol: "checklist", empty: .actions,
            parts: parts.filter { !$0.rows.isEmpty }
        ) {
            ToolbarItemGroup {}
        }
    }

    private static func lines(_ heading: ListGroup.Heading) -> [PhoneListPart.Line] {
        switch heading {
        case .person, .noPerson: heading.title.map { [.init(name: $0)] } ?? []
        default: []
        }
    }
}

/// Ideas for some day, by area.
struct PhoneSomedayView: View {
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @Query(filter: SomedayList.items) private var items: [Item]

    var body: some View {
        let parts = SomedayList.groups(items, today: day.today, doneSince: choices.doneSince(in: day)).map {
            let place = "someday/\($0.id)"
            return PhoneListPart(
                id: $0.id, place: place, lines: [.init(name: $0.area?.displayName ?? Area.noneName)],
                rows: ListRow.rows($0.items, subtasks: choices.subtaskRows(standsAlone: false, in: day, place: place)),
                dropGroup: $0.dropGroup)
        }
        PhoneList(
            name: "Someday", symbol: "moon.zzz", empty: .someday,
            parts: parts.filter { !$0.rows.isEmpty },
            toolbar: { ToolbarItemGroup {} }
        )
    }
}

/// The notes kept, by area and then by task; with `showsMeetings`, the meetings instead.
struct PhoneReferenceView: View {
    var showsMeetings = false
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @Query(filter: ReferenceList.items) private var items: [Item]

    var body: some View {
        let groups = ReferenceList.groups(items, today: day.today, doneSince: choices.doneSince(in: day), meetings: showsMeetings)
        let parts = groups.enumerated().map { index, group in
            var lines: [PhoneListPart.Line] = []
            if index == 0 || groups[index - 1].area?.id != group.area?.id {
                lines.append(.init(name: group.area?.displayName ?? Area.noneName))
            }
            if let project = group.project { lines.append(.init(name: project.displayTitle, isSub: !lines.isEmpty)) }
            let place = "\(showsMeetings ? "meetings" : "reference")/\(group.id)"
            return PhoneListPart(
                id: group.id, place: place, lines: lines, rows: choices.rows(group.items, standsAlone: true, in: day, place: place),
                dropGroup: group.dropGroup)
        }
        PhoneList(
            name: showsMeetings ? "Meetings" : "Notes", symbol: showsMeetings ? "person.2" : "books.vertical",
            empty: showsMeetings ? .meetings : .reference,
            parts: parts.filter { !$0.rows.isEmpty }
        ) {
            ToolbarItemGroup {}
        }
    }
}

/// What's been moved to the Trash, kept for 30 days. Put Back returns an item to its list, and
/// Empty Trash…, in its title menu, deletes everything for good.
struct PhoneTrashView: View {
    @Environment(\.modelContext) private var context
    @Environment(TasksDay.self) private var day
    @Query private var items: [Item]
    @State private var isEmptying = false

    var body: some View {
        let subtasks = SubtaskRows(nests: false, standsAlone: true, today: day.today, doneSince: day.start)
        // A query can still hold an item just deleted, and reading one stops the app, so the
        // items come from the store.
        let current = items.isEmpty ? [] : (try? context.fetch(FetchDescriptor<Item>())) ?? []
        let rows = ListRow.rows(TrashList.items(current), subtasks: subtasks)
        PhoneList(
            name: "Trash", symbol: "trash", empty: .trash,
            isTrash: true, parts: rows.isEmpty ? [] : [PhoneListPart(id: "trash", rows: rows)]
        ) {
            ToolbarItem(placement: .primaryAction) {
                Button("Empty Trash…", systemImage: "trash.slash", role: .destructive) { isEmptying = true }
                    .disabled(rows.isEmpty)
            }
        }
        .confirmationDialog("Empty the Trash?", isPresented: $isEmptying) {
            Button("Empty Trash", role: .destructive) {
                _ = TrashList.empty(in: context)
                try? context.save()
            }
            Button(SheetWords.dont("Empty Trash"), role: .cancel) {}
        } message: {
            Text("Everything in it will be deleted. This can't be undone.")
        }
    }
}
