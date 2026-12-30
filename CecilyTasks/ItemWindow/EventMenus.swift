import SwiftData
import SwiftUI
import TasksCore

/// A calendar's colour as a small dot.
struct CalendarDot: View {
    let calendarID: String

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.text(.detail))
            .foregroundStyle(CalendarFeed.shared.color(of: calendarID) ?? .secondary)
            .accessibilityHidden(true)
    }
}

/// An event's meeting lists: To Raise and Tasks of the note it's linked to. With no note linked,
/// the Tasks heading's + makes one for it and starts a new task from it.
struct EventToRaise: View {
    let event: CalendarEvent
    let maxHeight: CGFloat
    @Query(filter: ReferenceList.openNotes) private var notes: [Item]

    var body: some View {
        if event.seriesID.isEmpty {
            Text("This calendar doesn't identify its events, so they can't have notes or things to raise.")
                .foregroundStyle(.secondary)
        } else if let note = AgendaEvents.linkedNote(for: event, in: notes) {
            MeetingLists(meeting: note, maxHeight: maxHeight)
        } else {
            EventTasksHeading(event: event)
        }
    }
}
