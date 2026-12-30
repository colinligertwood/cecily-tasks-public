import AppKit
import Contacts
import EventKit
import Foundation
import TasksCore

/// What only the Mac does with events: asks for the people's names in Contacts, and shows an
/// event in the Calendar app.
extension CalendarFeed {
    /// Asks for access to Contacts, for the people's names, if it hasn't been asked for, and reads
    /// the details again when it's given.
    func askForContacts() async {
        guard isShowing, CNContactStore.authorizationStatus(for: .contacts) == .notDetermined else { return }
        guard (try? await Self.contacts.requestAccess(for: .contacts)) == true else { return }
        detailsRead = [:]
        namesRevision += 1
    }

    /// The meeting `event` has to join, unless it's cancelled.
    func meetingToJoin(_ event: CalendarEvent) -> MeetingLink? {
        event.isCancelled ? nil : details(of: event)?.meetingLink
    }

    /// The link that shows `event` in the Calendar app, while it's read (`CalendarLink`).
    func calendarLink(of event: CalendarEvent) -> URL? {
        guard let found = eventKitEvents[event.id] else { return nil }
        return CalendarLink.show(
            identifier: found.calendarItemIdentifier, start: found.startDate, isAllDay: found.isAllDay,
            isOccurrence: found.hasRecurrenceRules || found.isDetached)
    }

    /// The link that shows the series with `id` in the Calendar app: its next event that hasn't
    /// ended, or its last when they all have, when one is read.
    func calendarLink(ofSeries id: String) -> URL? {
        let series = AgendaEvents.seriesID(id)
        let read = events.filter { $0.seriesID == series }.sorted { $0.start < $1.start }
        return (read.first { $0.end > .now } ?? read.last).flatMap(calendarLink(of:))
    }

    /// Opens `link`, from `calendarLink(of:)`, in the Calendar app.
    static func openInCalendar(_ link: URL) {
        guard let calendar = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.open([link], withApplicationAt: calendar, configuration: NSWorkspace.OpenConfiguration())
    }
}
