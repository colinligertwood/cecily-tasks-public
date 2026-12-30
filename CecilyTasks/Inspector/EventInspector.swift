import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

extension EventPerson.Reply {
    /// The reply, in words.
    var name: String {
        switch self {
        case .accepted: "Accepted"
        case .maybe: "Maybe"
        case .declined: "Declined"
        case .noResponse: "No Response"
        }
    }

    /// The reply's symbol, beside someone invited.
    var symbol: String {
        switch self {
        case .accepted: "checkmark.circle"
        case .maybe: "questionmark.circle"
        case .declined: "xmark.circle"
        case .noResponse: "circle.dotted"
        }
    }
}

/// An event's details, one row each: when it is, how it moved and repeats, its location, rooms
/// and link, its calendar, and the item it's linked to. A detail it doesn't have is left out.
struct EventDetailRows: View {
    let event: CalendarEvent
    @Query(filter: ReferenceList.openNotes) private var notes: [Item]
    @State private var isChoosingNote = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let details = CalendarFeed.shared.details(of: event)
        ForEach(EventDetail.all(of: event, details)) { detail in
            DetailRow(detail.name, symbol: detail.symbol) { value(of: detail, details) }
        }
    }

    @ViewBuilder private func value(of detail: EventDetail, _ details: CalendarFeed.Details?) -> some View {
        switch detail {
        case .when:
            Text(event.fullWhen)
                .truncationMode(.middle)
                .help(event.fullWhen)
        case .movedFrom(let moved):
            Text(moved.formatted(EventDetail.dayAndTime))
        case .repeats(let repeats, let changedAlone):
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Text(repeats).help(repeats)
                if changedAlone { Text(EventDetail.changedAlone).foregroundStyle(.secondary) }
            }
        case .location(let location):
            Text(location).textSelection(.enabled).help(location)
        case .room(_, let room):
            Text(room).textSelection(.enabled).help(room)
        case .link(let link):
            Link(link.host() ?? link.absoluteString, destination: link).help(link.absoluteString)
        case .calendar:
            HStack(spacing: Spacing.small) {
                CalendarDot(calendarID: event.calendarID)
                Text(CalendarFeed.shared.name(of: event.calendarID) ?? "")
            }
            .help(details?.account ?? "")
        case .meeting:
            let linked = AgendaEvents.linkedNote(for: event, in: notes)?.displayTitle
            ValueButton(linked.map { .value($0) } ?? .none) { isChoosingNote = true }
                .choiceMenu(isPresented: $isChoosingNote) { DetailChoices.note(for: event, among: notes, model: model) }
                .help(linked ?? "None")
        }
    }
}

/// What can be done with the event, on one row: Join its video meeting, its service named in the
/// tooltip, when it has one and isn't cancelled, with a button that copies its link; and Notes…,
/// which shows the calendar's notes in a sheet, with one that copies them as plain text. Nothing
/// when it has neither a meeting nor notes.
private struct EventActions: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model
    @State private var showsNotes = false

    var body: some View {
        let details = CalendarFeed.shared.details(of: event)
        let meeting = event.isCancelled ? nil : details?.meetingLink
        let notes = details?.notes
        if meeting != nil || notes != nil {
            HStack(spacing: Spacing.small) {
                if let meeting {
                    Link(destination: meeting.url) {
                        Label("Join", systemImage: "video")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Join the \(meeting.service) meeting")
                    .fixedSize()
                    CopyButton(help: "Copy the meeting's link") { model.copy(meeting.url.absoluteString) }
                }
                Button("Notes…", systemImage: "note.text") { showsNotes = true }
                    .disabled(notes == nil)
                    .fixedSize()
                CopyButton(help: "Copy the calendar's notes") { if let notes { model.copy(EventNotes.plainText(notes)) } }
                    .disabled(notes == nil)
            }
            .sheet(isPresented: $showsNotes) { CalendarNotesSheet(event: event) }
        }
    }
}

/// A button that shows an event in the Calendar app, with the link from
/// `CalendarFeed.calendarLink(of:)`.
struct OpenInCalendarButton: View {
    let link: URL

    var body: some View {
        Button("Open in Calendar", systemImage: "calendar") { CalendarFeed.openInCalendar(link) }
    }
}

/// A small button with the copy symbol, saying what it copies when the pointer is over it.
private struct CopyButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button("Copy", systemImage: "doc.on.doc", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(help)
            .accessibilityLabel(help)
    }
}

/// A row of an event's details: its name with a symbol, as an item's details are, and its value,
/// drawn as a form draws a labelled value, on one line, cut short with "…" when there isn't room.
private struct DetailRow<Value: View>: View {
    let name: String
    let symbol: String
    @ViewBuilder let value: Value

    init(_ name: String, symbol: String, @ViewBuilder value: () -> Value) {
        self.name = name
        self.symbol = symbol
        self.value = value()
    }

    var body: some View {
        LabeledContent {
            value
                .lineLimit(1)
                .truncationMode(.tail)
        } label: {
            Label(name, systemImage: symbol)
                .labelStyle(DetailLabelStyle())
                .lineLimit(1)
        }
    }
}

/// Someone invited, on one line: their name, with their email address in its tooltip, then
/// whether they're the organiser or optional, and their reply as a symbol.
private struct PersonRow: View {
    let person: EventPerson
    let isOrganizer: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(person.isYou ? "\(person.displayName) (you)" : person.displayName)
                .lineLimit(1)
                .help(person.email ?? "")
                .textSelection(.enabled)
            Spacer()
            if isOrganizer || person.isOptional {
                Text(isOrganizer ? "Organizer" : "Optional")
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
            }
            if !isOrganizer {
                Image(systemName: person.reply.symbol)
                    .foregroundStyle(.secondary)
                    .help(person.reply.name)
                    .accessibilityLabel(person.reply.name)
            }
        }
    }
}

/// The inspector's view of a selected or open event: its title (struck through and grey when it's
/// cancelled), with a calendar button beside it, which shows it in the Calendar app; then on one row what can be
/// done with it (`EventActions`); then its details, read-only, as tall as they are, and under them
/// the people invited, one line each, the organiser first, under a heading that stays put, in a
/// box filling the rest of the height whose rows scroll within it.
struct EventInspector: View {
    let event: CalendarEvent

    var body: some View {
        let people = CalendarFeed.shared.details(of: event)?.people
        let invited = (people?.organizer.map { [$0] } ?? []) + (people?.groups ?? []).flatMap(\.people)
        VStack(spacing: 0) {
            FitsHeight {
                details
                    .scrollDisabled(true)
                    .contentMargins(.bottom, invited.isEmpty ? nil : 0, for: .scrollContent)
            }
            if !invited.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    HStack(spacing: Spacing.small) {
                        Text("People")
                            .font(.text(.section))
                            .foregroundStyle(.secondary)
                        HeadingCount(text: invited.count.formatted(), spoken: invited.count == 1 ? "1 person" : "\(invited.count) people")
                    }
                    .padding(.leading, Spacing.row)
                    GroupBox {
                        ScrollView {
                            VStack(alignment: .leading, spacing: Spacing.small) {
                                ForEach(invited) { person in
                                    PersonRow(person: person, isOrganizer: person.id == people?.organizer?.id)
                                }
                            }
                            .padding(Spacing.small)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
                .padding(.horizontal, Spacing.row)
                .padding(.bottom, Spacing.large)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task { await CalendarFeed.shared.askForContacts() }
    }

    /// Its title and its details, as tall as they are.
    private var details: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    Text(event.displayTitle)
                        .font(.text(.heading))
                        .strikethrough(event.isCancelled)
                        .foregroundStyle(event.isCancelled ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let link = CalendarFeed.shared.calendarLink(of: event) {
                        OpenInCalendarButton(link: link)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.circle)
                            .help("Open in Calendar")
                    }
                }
                EventActions(event: event)
            }
            Section("Details") { EventDetailRows(event: event) }
        }
        .formStyle(.grouped)
    }
}

/// Its content at the width it's offered, as tall as the content is at that width, whatever
/// width the content would rather have.
private struct FitsHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let height = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)).height
        return CGSize(width: proposal.width ?? content.sizeThatFits(.unspecified).width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
