import CecilyKit
import SwiftData
import SwiftUI
import TasksCore
import UniformTypeIdentifiers
import WebKit

/// An open event's notes, filling the rest of it, with the cursor in them as its window opens: those kept in the item linked to it
/// (`EventItemNotes`), or, when the calendar doesn't identify the event so it can't be linked,
/// its notes from the calendar. The calendar's notes are otherwise the inspector's.
struct EventNotesArea: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model

    var body: some View {
        if !event.seriesID.isEmpty {
            EventItemNotes(container: model.container, event: event, focusesOnOpen: true)
                .id(event.seriesID)
        } else if let calendarNotes = CalendarFeed.shared.details(of: event)?.notes {
            EventNotesView(notes: calendarNotes)
        } else {
            Text("No notes from the calendar.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// An event's notes from its calendar, in a sheet opened from the inspector, with Done to close it.
struct CalendarNotesSheet: View {
    let event: CalendarEvent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(event.displayTitle)
                .font(.text(.heading))
            Group {
                if let notes = CalendarFeed.shared.details(of: event)?.notes {
                    EventNotesView(notes: notes)
                } else {
                    Text("No notes from the calendar.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            SheetButtons(title: "Done", confirm: { dismiss() })
        }
        .padding(Spacing.wide)
        .frame(minWidth: 720, idealWidth: 860, minHeight: 520, idealHeight: 680)
    }
}

/// An event's notes from its calendar, as a web page (`EventNotes.page`), which nothing outside
/// it can add to: no scripts, and nothing loaded from elsewhere. A clicked link opens in the
/// browser. It fills the space it's given, and scrolls.
private struct EventNotesView: View {
    let notes: String
    @State private var page: WebPage = {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.loadsSubresources = false
        configuration.defaultNavigationPreferences.allowsContentJavaScript = false
        return WebPage(configuration: configuration, navigationDecider: LinksOpenOutside())
    }()

    var body: some View {
        WebView(page)
            .webViewContentBackground(.hidden)
            .task(id: notes) {
                do {
                    for try await _ in page.load(html: EventNotes.page(notes)) {}
                } catch {}
            }
    }
}

/// Lets the notes' own page load, and opens a link that's clicked in the app chosen for it instead.
private struct LinksOpenOutside: WebPage.NavigationDeciding {
    func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async
        -> WKNavigationActionPolicy
    {
        guard let url = action.request.url, url.absoluteString != "about:blank" else { return .allow }
        if action.navigationType == .linkActivated {
            LinkApps.open(url)
        }
        return .cancel
    }
}

/// The open event's title, as an open item's is: struck through and grey when it's cancelled.
/// Its details, its video meeting and the item it's linked to are the inspector's, and Join is in
/// its window's toolbar too.
private struct EventHeading: View {
    let event: CalendarEvent

    var body: some View {
        Text(event.displayTitle)
            .font(.text(.title))
            .strikethrough(event.isCancelled)
            .foregroundStyle(event.isCancelled ? .secondary : .primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An event open on the Mac, laid out as an open item is: its title, its notes filling the
/// space, the attachments of the item it's linked to, then what's to be raised there; or, in its window, the journal of that item (`EventJournal`) when it's chosen. Files
/// dropped on it, or pasted, are added to that item.
struct EventPage: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path
    @Query(filter: ReferenceList.openNotes) private var notes: [Item]
    @State private var height: CGFloat = 600
    @State private var isDropTarget = false

    var body: some View {
        let note = AgendaEvents.linkedNote(for: event, in: notes)
        VStack(alignment: .leading, spacing: Spacing.medium) {
            EventHeading(event: event)
            if path.showsJournal && !event.seriesID.isEmpty {
                EventJournal(event: event)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                EventNotesArea(event: event)
                    .frame(maxHeight: .infinity)
                if let note { AttachmentsSection(item: note) }
                Divider()
                EventToRaise(event: event, maxHeight: Spacing.openListHeight(in: height))
            }
        }
        .attachmentDrops(onto: note, model: model, isTargeted: $isDropTarget)
        .dropHighlight(isDropTarget, in: RoundedRectangle(cornerRadius: Spacing.small).inset(by: -Spacing.small))
        .onPasteCommand(of: [.fileURL, .image, .pdf]) { providers in
            if let note { model.attach(providers, to: note) }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            height = $0
        }
        .openPage(.event(event))
    }
}
