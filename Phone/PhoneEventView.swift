import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// An event, laid out as an item is: its title, as the calendar has it, struck through when it's
/// cancelled; its notes, kept in the note linked to its series, that note's
/// attachments, and what's to be raised there. With no note linked, the first notes saved make
/// one, named like the event and linked to it. An event its calendar doesn't identify can't have them, and shows the calendar's
/// notes. Join, for its video meeting, and Details are in the toolbar.
struct PhoneEventView: View {
    let event: CalendarEvent
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Query(filter: ReferenceList.openNotes) private var notes: [Item]
    @State private var showsDetails = false
    @State private var openedNote: UUID?
    @State private var attachments = PhoneAttachmentState()

    var body: some View {
        let note = AgendaEvents.linkedNote(for: event, in: notes)
        let details = CalendarFeed.shared.details(of: event)
        let meeting = event.isCancelled ? nil : details?.meetingLink
        List {
            Section {
                Text(event.displayTitle)
                    .font(.role(.title))
                    .strikethrough(event.isCancelled)
                    .foregroundStyle(event.isCancelled ? .secondary : .primary)
                    .textSelection(.enabled)
            }
            if event.seriesID.isEmpty {
                if let calendarNotes = details?.notes {
                    Section("Notes") {
                        PhoneCalendarNotesText(notes: calendarNotes)
                    }
                }
                Section {
                } footer: {
                    Text("This calendar doesn't identify its events, so they can't have notes or things to raise here.")
                }
            } else {
                PhoneEventNotes(event: event, noteID: note?.id, container: context.container)
                    .id(event.seriesID)
                if let note {
                    PhoneAttachments(item: note, state: attachments)
                    PhoneToRaise(meeting: note)
                        .id(note.id)
                    PhoneSubtasks(task: note)
                        .id(note.id)
                }
            }
        }
        .clearOfBar()
        .attachmentSheets(for: note, state: attachments)
        .navigationTitle(event.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let meeting {
                ToolbarItem(placement: .primaryAction) {
                    Button("Join", systemImage: "video") { openURL(meeting.url) }
                        .accessibilityHint("Joins the \(meeting.service) meeting")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Details", systemImage: "info.circle") { showsDetails = true }
            }
        }
        .sheet(isPresented: $showsDetails) {
            PhoneEventDetails(event: event, note: note) { openedNote = $0 }
        }
        .navigationDestination(item: $openedNote) { PhoneItemView(id: $0) }
        .environment(\.openURL, OpenURLAction { url in url.scheme == NoteLink.scheme ? .discarded : .systemAction })
    }
}

/// The notes of the note linked to an event's series, as an item's are shown and edited; with none
/// linked, empty, and the first save goes in the note linked by then, or makes one. A note linked
/// to the event while it's open takes their place, with what was typed and not yet saved.
private struct PhoneEventNotes: View {
    let event: CalendarEvent
    let noteID: UUID?
    let container: ModelContainer
    @State private var draft: NoteDraft

    init(event: CalendarEvent, noteID: UUID?, container: ModelContainer) {
        self.event = event
        self.noteID = noteID
        self.container = container
        _draft = State(initialValue: Self.draft(for: noteID, event: event, container: container))
    }

    var body: some View {
        PhoneNotes(draft: draft)
            .onChange(of: noteID) { _, id in
                guard id != draft.itemID else { return }
                draft.save()
                guard id != draft.itemID else { return }
                let unsaved = draft.problem == nil ? nil : draft.current
                draft = Self.draft(for: id, event: event, container: container)
                if id == nil, let unsaved { draft.typed(unsaved) }
            }
    }

    private static func draft(for noteID: UUID?, event: CalendarEvent, container: ModelContainer) -> NoteDraft {
        if let noteID { return NoteDraft(container: container, itemID: noteID) }
        return NoteDraft(container: container) { context in AgendaEvents.note(for: event, in: context).note }
    }
}

/// An event's details, as the Mac's inspector has them, in a sheet: when it is, how it moved and
/// repeats, its location, rooms and link, and its calendar; the note it's linked to, which `open`
/// opens; and at the bottom the calendar's notes. A detail it doesn't have is left out.
private struct PhoneEventDetails: View {
    let event: CalendarEvent
    let note: Item?
    let open: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let details = CalendarFeed.shared.details(of: event)
        NavigationStack {
            Form {
                Section {
                    ForEach(EventDetail.all(of: event, details).filter { $0 != .meeting }) { shown in
                        detail(shown.name, symbol: shown.symbol) { value(of: shown) }
                    }
                }
                if !event.seriesID.isEmpty {
                    Section {
                        Button {
                            if let note {
                                dismiss()
                                open(note.id)
                            }
                        } label: {
                            LabeledContent {
                                HStack(spacing: 8) {
                                    Text(note?.displayTitle ?? "None")
                                        .foregroundStyle(.secondary)
                                    if note != nil {
                                        Image(systemName: "chevron.forward")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                            .accessibilityHidden(true)
                                    }
                                }
                            } label: {
                                Label {
                                    Text(EventDetail.meeting.name).foregroundStyle(Color.primary)
                                } icon: {
                                    Image(systemName: EventDetail.meeting.symbol)
                                }
                            }
                        }
                        .disabled(note == nil)
                    }
                }
                if let notes = details?.notes {
                    Section("Calendar Notes") {
                        PhoneCalendarNotesText(notes: notes)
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

    /// What a detail says, after its name.
    @ViewBuilder private func value(of detail: EventDetail) -> some View {
        switch detail {
        case .when:
            Text(event.fullWhen)
        case .movedFrom(let moved):
            Text(moved.formatted(EventDetail.dayAndTime))
        case .repeats(let repeats, let changedAlone):
            VStack(alignment: .leading, spacing: 2) {
                Text(repeats)
                if changedAlone { Text(EventDetail.changedAlone).foregroundStyle(.secondary) }
            }
        case .location(let location), .room(_, let location):
            Text(location).textSelection(.enabled)
        case .link(let link):
            Link(link.host() ?? link.absoluteString, destination: link)
        case .calendar:
            HStack(spacing: 8) {
                Image(systemName: "circle.fill")
                    .font(.caption2)
                    .foregroundStyle(CalendarFeed.shared.color(of: event.calendarID) ?? .secondary)
                    .accessibilityHidden(true)
                Text(CalendarFeed.shared.name(of: event.calendarID) ?? "")
            }
        case .meeting:
            EmptyView()
        }
    }

    private func detail<Value: View>(_ name: String, symbol: String, @ViewBuilder value: () -> Value) -> some View {
        LabeledContent {
            value()
        } label: {
            Label(name, systemImage: symbol)
        }
    }
}

/// The calendar's notes for an event, as plain text, with their links and addresses tappable.
private struct PhoneCalendarNotesText: View {
    let notes: String

    var body: some View {
        let text = EventNotes.plainText(notes)
        var shown = AttributedString(text)
        for found in EventNotes.links(in: text) {
            if let range = Range(found.range, in: text).flatMap({ Range($0, in: shown) }) {
                shown[range].link = found.url
            }
        }
        return Text(shown)
            .textSelection(.enabled)
    }
}
