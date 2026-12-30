import CecilyKit
import SwiftData
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// An open task: a way to the task it's a subtask of, its title, its notes filling the space and
/// scrolling, its attachments, then its subtasks, or for a meeting what's to be raised there; or,
/// while its window shows its journal, its title over its journal. Its details are the
/// inspector's.
/// With `focusesNotes`, the cursor goes in the notes when it opens, unless a field already has it.
/// Files dropped on it, or pasted on the Mac, are added as attachments.
struct OpenTaskContent: View {
    let item: Item
    var focusesNotes = false
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    @State private var height: CGFloat = 600
    @State private var isDropTarget = false

    var body: some View {
        page
            .attachmentDrops(onto: item, model: model, isTargeted: $isDropTarget)
            .dropHighlight(isDropTarget, in: RoundedRectangle(cornerRadius: Spacing.small).inset(by: -Spacing.small))
            .onPasteCommand(of: [.fileURL, .image, .pdf]) { providers in model.attach(providers, to: item) }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                height = $0
            }
    }

    /// One page: its title, under the task it's under, then its notes, attachments and subtasks,
    /// or its journal.
    private var page: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                parentLink
                titleField
            }
            if path.showsJournal {
                JournalSection(item: item)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                notes
                AttachmentsSection(item: item)
                Divider()
                subtasks
            }
        }
    }

    /// The task it's under, quietly above its title, which opens the task.
    @ViewBuilder private var parentLink: some View {
        if let parent = item.parent {
            Button {
                model.openParent(of: item)
            } label: {
                Label(parent.displayTitle, systemImage: "arrow.up")
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.borderless)
            .help("Open \(parent.displayTitle)")
            .accessibilityLabel("Open \(parent.displayTitle)")
        }
    }

    private var notes: some View {
        ItemNotes(container: model.container, item: item, focusesOnOpen: focusesNotes)
            .id(item.id)
            .frame(maxHeight: .infinity)
    }

    /// A meeting's To Raise list and tasks, or a task's subtasks, or a note's sub-notes. A note
    /// that's no longer a meeting keeps its meeting lists while they have something in them.
    @ViewBuilder private var subtasks: some View {
        let listHeight = Spacing.openListHeight(in: height)
        if item.isMeeting {
            MeetingLists(meeting: item, maxHeight: listHeight)
        } else if !(item.raisingsHere ?? []).isEmpty || !(item.meetingTasks ?? []).isEmpty {
            MeetingLists(meeting: item, maxHeight: listHeight)
            SubtasksSection(task: item, maxHeight: listHeight)
        } else {
            SubtasksSection(task: item, maxHeight: listHeight)
        }
    }

    private var titleField: some View {
        DoneTypingField("Title", text: item.title, axis: .vertical, kind: .title) { title in
            model.edit([item], named: "Change Title") { $0.setTitle(title.replacing("\n", with: " ")) }
        }
        .id(item.id)
    }
}

/// An item open on the Mac, with the cursor in its notes.
struct ItemPage: View {
    let opened: Opened
    @Query private var found: [Item]

    init(itemID: UUID) {
        opened = .item(itemID)
        _found = Query(filter: #Predicate<Item> { $0.id == itemID })
    }

    var body: some View {
        Group {
            if let item = found.first {
                OpenTaskContent(item: item, focusesNotes: true)
            } else {
                ItemNotFound()
            }
        }
        .openPage(opened)
    }
}
