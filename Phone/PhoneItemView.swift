import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// An item: its title, which can be changed, under the task it's under, which opens the task;
/// its notes, shown as Markdown and edited as their
/// source; its attachments; for a meeting, what's to be raised there; and its subtasks, each opening the same way, with its details in a
/// sheet. Links in the notes to web pages open in the browser.
struct PhoneItemView: View {
    @Environment(TasksDay.self) private var day
    @Environment(\.modelContext) private var context
    @Query private var found: [Item]
    @State private var showsDetails = false
    @State private var opensTask = false
    @State private var attachments = PhoneAttachmentState()

    init(id: UUID) {
        _found = Query(filter: #Predicate<Item> { $0.id == id })
    }

    var body: some View {
        if let item = found.first {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Spacing.rowLines) {
                        if let task = item.parent {
                            PhoneTaskLink(task: task) { opensTask = true }
                        }
                        PhoneTitleField(item: item)
                    }
                }
                PhoneItemNotes(item: item, container: context.container)
                    .id(item.id)
                PhoneAttachments(item: item, state: attachments)
                if item.calendarEventID != nil {
                    PhoneToRaise(meeting: item)
                        .id(item.id)
                }
                PhoneSubtasks(task: item)
            }
            .clearOfBar()
            .attachmentSheets(for: item, state: attachments)
            .navigationTitle(item.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The title field names the item, so the bar doesn't.
                ToolbarItem(placement: .principal) { EmptyView() }
                ToolbarItem(placement: .primaryAction) {
                    Button("Details", systemImage: "info.circle") { showsDetails = true }
                }
            }
            .sheet(isPresented: $showsDetails) { PhoneItemInspector(item: item) }
            .navigationDestination(isPresented: $opensTask) {
                if let task = item.parent { PhoneItemView(id: task.id) }
            }
            .environment(\.openURL, OpenURLAction { url in url.scheme == NoteLink.scheme ? .discarded : .systemAction })
        } else {
            let words = EmptyScreen.notFound.words(on: day.today)
            ContentUnavailableView(words.title, systemImage: "questionmark.circle", description: Text(words.line))
        }
    }

}

/// The task an item is under, quietly above its title, which `opens` the task.
private struct PhoneTaskLink: View {
    let task: Item
    let opens: () -> Void

    var body: some View {
        Button(action: opens) {
            HStack(spacing: TagView.symbolGap) {
                Image(systemName: "arrow.up")
                Text(task.displayTitle)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Open \(task.displayTitle)")
    }
}

/// An item's title, saved when it's done being typed: on Return, when it loses the cursor, when
/// the page goes and before a sync, as one step that can be undone. A line break pasted in is a
/// space. A trashed item's title isn't changed.
private struct PhoneTitleField: View {
    let item: Item
    @Environment(\.modelContext) private var context
    @Environment(PhoneUndo.self) private var undo
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Title", text: $text, axis: .vertical)
            .font(.role(.title))
            .strikethrough(item.isDone)
            .foregroundStyle(item.isDone ? .secondary : .primary)
            .disabled(item.isInTrash)
            .focused($isFocused)
            .submitLabel(.done)
            .onSubmit(save)
            .onAppear { text = item.title }
            .onChange(of: item.title) { _, title in if !isFocused { text = title } }
            .onChange(of: isFocused) { _, focused in if !focused { save() } }
            .onDisappear(perform: save)
            .onReceive(NotificationCenter.default.publisher(for: .willSync)) { _ in save() }
            .onChange(of: text) { _, typed in
                guard typed.contains("\n") else { return }
                let isReturn = typed.hasSuffix("\n") && typed.count { $0 == "\n" } == 1
                text = isReturn ? String(typed.dropLast()) : typed.replacing("\n", with: " ")
                if isReturn { isFocused = false }
            }
    }

    private func save() {
        guard item.modelContext != nil, !item.isDeleted, !item.isInTrash else { return }
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != item.title else {
            if title.isEmpty { text = item.title }
            return
        }
        undo.edit([item], named: "Change Title", in: context) { $0.setTitle(title) }
    }
}

/// An item's notes, as `PhoneNotes` shows them, locked when it's in the Trash.
private struct PhoneItemNotes: View {
    let item: Item
    @State private var draft: NoteDraft

    init(item: Item, container: ModelContainer) {
        self.item = item
        _draft = State(initialValue: NoteDraft(container: container, itemID: item.id, text: item.body))
    }

    var body: some View {
        PhoneNotes(draft: draft, isLocked: item.isInTrash)
    }
}

/// Notes: shown as Markdown (`NotesMarkdown`), and edited as their source after Edit, saved as the
/// Mac's are (`NoteDraft`): a moment after typing stops, when the editor goes and before a sync.
/// Locked notes are shown, not edited, and left out when there are none.
struct PhoneNotes: View {
    let draft: NoteDraft
    var isLocked = false
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if !isLocked || !draft.current.isEmpty {
            notes
        }
    }

    private var notes: some View {
        Section {
            if isEditing {
                TextEditor(text: Binding(get: { draft.current }, set: { draft.typed($0) }))
                    .focused($isFocused)
                    .frame(minHeight: 180)
            } else if draft.current.isEmpty {
                if !isLocked { Button("Add Notes") { edit() } }
            } else {
                NotesMarkdown(markdown: draft.current)
                    .textSelection(.enabled)
            }
        } header: {
            HStack {
                Text("Notes")
                Spacer()
                if isEditing {
                    Button("Done") {
                        draft.save()
                        isEditing = false
                    }
                    .fontWeight(.semibold)
                } else if !draft.current.isEmpty, !isLocked {
                    Button("Edit") { edit() }
                }
            }
            .textCase(nil)
        }
        .onDisappear { draft.save() }
    }

    private func edit() {
        isEditing = true
        isFocused = true
    }
}

/// A task's subtasks, in their order, those done today only while the lists show what's done: each
/// ticked done with its circle, opened with a tap, swiped as every list's rows are and put in
/// another place by dragging, and a new one added at the end, each a step that can be undone. A new subtask is a draft here until it has a title, saved on
/// Next, which starts another, when the field loses the cursor, when the page goes and before a
/// sync, and dropped when it's left empty. A trashed task's subtasks are shown, not changed. A
/// note's are its sub-notes, with no circles. A meeting's are the tasks that came out of it, in
/// the order they were made, and a new one is a task from it.
/// With no task yet, `makeTask` gives it as the first subtask is saved, and undoing the subtask
/// leaves it. A subtask that can't go under its task keeps its field, with what was typed.
struct PhoneSubtasks: View {
    let task: Item?
    var makeTask: ((ModelContext) -> Item)?
    @Environment(\.modelContext) private var context
    @Environment(TasksDay.self) private var day
    @Environment(PhoneUndo.self) private var undo
    @Environment(PhoneMoving.self) private var moving
    @Environment(PhoneViewChoices.self) private var choices
    @State private var draft: NewItemDraft?
    /// The task `makeTask` made, until `task` is it.
    @State private var made: Item?
    /// Set from Next until the next field has the cursor, so the moment between isn't taken as
    /// leaving it.
    @State private var isStartingNext = false
    @FocusState private var isTyping: Bool

    /// The task, or the one `makeTask` gave, unless an undo has deleted it since.
    private var current: Item? { task ?? made.flatMap { $0.isDeleted || $0.modelContext == nil ? nil : $0 } }

    var body: some View {
        let isMeeting = current?.isMeeting ?? false
        let subtasks = SubItemList(
            (isMeeting ? current?.meetingTasks : current?.children) ?? [], order: isMeeting ? .made : .list, showsAllDone: false,
            doneSince: choices.doneSince(in: day)
        ).items
        let isLocked = current?.isInTrash ?? false
        let takesMore = current.map { !isLocked && ($0.takesSubItems || isMeeting) } ?? (makeTask != nil)
        let isNotes = !isMeeting && !(current?.takesDone ?? true)
        if !subtasks.isEmpty || takesMore {
            Section(isMeeting ? "Tasks" : isNotes ? "Sub-notes" : "Subtasks") {
                ForEach(subtasks) { subtask in
                    HStack(spacing: 12) {
                        if subtask.takesDone {
                            Button(subtask.isDone ? "Not Done" : "Done", systemImage: subtask.isDone ? "checkmark.circle" : "circle") {
                                undo.toggleDone([subtask], today: day.today, in: context)
                            }
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .foregroundStyle(subtask.isDone ? .secondary : .tertiary)
                            .buttonStyle(.borderless)
                            .disabled(isLocked)
                        }
                        NavigationLink {
                            PhoneItemView(id: subtask.id)
                        } label: {
                            PhoneRow(item: subtask, under: task)
                        }
                    }
                    .swipeActions {
                        ForEach(PhoneSwipe.standard(for: subtask, today: day.today, undo: undo, moving: moving, in: context), id: \.title) { swipe in
                            Button(swipe.title, systemImage: swipe.symbol, role: swipe.isDestructive ? .destructive : nil, action: swipe.action)
                        }
                    }
                    .moveDisabled(isLocked || isMeeting)
                }
                .onMove { from, to in move(subtasks, from: from, to: to) }
                if draft != nil {
                    TextField(current?.newSubItemTitle ?? "New Subtask", text: Binding(get: { draft?.title ?? "" }, set: { draft?.title = $0 }))
                        .focused($isTyping)
                        .submitLabel(.next)
                        .onSubmit { add(andNext: true) }
                        .onChange(of: isTyping) { _, typing in
                            if typing {
                                isStartingNext = false
                            } else if !isStartingNext {
                                add(andNext: false)
                            }
                        }
                        .onDisappear { add(andNext: false) }
                        .onReceive(NotificationCenter.default.publisher(for: .willSync)) { _ in add(andNext: false) }
                } else if takesMore {
                    Button(isMeeting ? "Add Task" : isNotes ? "Add Note" : "Add Subtask", systemImage: "plus") {
                        draft = newDraft()
                        isTyping = true
                    }
                }
            }
        }
    }

    private func move(_ subtasks: [Item], from: IndexSet, to: Int) {
        var order = subtasks
        order.move(fromOffsets: from, toOffset: to)
        guard order.map(\.id) != subtasks.map(\.id) else { return }
        let step = Clarifier.Undo(subtasks, title: subtasks.first?.title ?? "")
        Item.putInOrder(order)
        try? context.save()
        undo.record([step], named: "Move", in: context)
    }

    /// A draft for the next subtask, at the end of the task's, or with no task yet, to go under
    /// the one `makeTask` makes.
    private func newDraft() -> NewItemDraft? {
        guard let current else { return makeTask == nil ? nil : NewItemDraft(.subtask(of: UUID())) }
        return NewItemDraft.subItem(of: current)
    }

    /// Makes the subtask typed, when it has a title, under the task as it is now, or under the
    /// one `makeTask` gives when there's none yet; with `andNext`, starts another, and otherwise
    /// puts the field away.
    private func add(andNext: Bool) {
        guard var typed = draft else { return }
        var steps: [Clarifier.Undo] = []
        if let current {
            if let next = NewItemDraft.subItem(of: current) { typed.place = next.place }
        } else if !typed.isEmpty, let makeTask {
            let task = makeTask(context)
            made = task
            typed.place = NewItemDraft.subItem(of: task)?.place ?? .subtask(of: task.id)
        }
        if let subtask = typed.make(in: context) {
            steps.append(subtask.undo)
        } else if !typed.isEmpty {
            try? context.save()
            draft = typed
            return
        }
        if !steps.isEmpty {
            try? context.save()
            let isTask = current?.isMeeting ?? false
            undo.record(steps, named: isTask ? "New Task" : "New Subtask", saying: isTask ? "Task added" : "Subtask added", in: context)
        }
        if andNext {
            isStartingNext = true
            draft = newDraft()
            isTyping = true
        } else {
            draft = nil
        }
    }
}

extension Item {
    /// Whether it's in the Trash, by itself or with a task it's under. Its page is then shown, not
    /// changed.
    var isInTrash: Bool { isTrashed || ancestors.contains(where: \.isTrashed) }
}
