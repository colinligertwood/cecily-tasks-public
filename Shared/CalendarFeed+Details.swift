import EventKit
import TasksCore

#if os(macOS)
    import Contacts
#endif

/// An event's details from Calendar, for its inspector on the Mac and its page's Details on
/// iPhone. On the Mac the people invited have their names in Contacts.
extension CalendarFeed {
    /// The event's details from Calendar, while it's read.
    func details(of event: CalendarEvent) -> Details? {
        _ = namesRevision
        if let read = detailsRead[event.id] { return read }
        guard let found = eventKitEvents[event.id] else { return nil }
        let details = Self.details(of: found)
        detailsRead[event.id] = details
        return details
    }

    /// The name of the room the event is in, the first by name when it has several, as Calendar has
    /// it, while it's read. It doesn't look up the people invited, as `details(of:)` does.
    func room(of event: CalendarEvent) -> String? {
        guard let found = eventKitEvents[event.id] else { return nil }
        let rooms = (found.attendees ?? []).map { EventPerson($0, name: nil) }.filter(\.isRoom).map(\.displayName)
        return rooms.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.first
    }

    private static func details(of found: EKEvent) -> Details {
        let location = found.location?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let notes = found.notes?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let original = found.isDetached ? found.occurrenceDate : nil
        let person = { (participant: EKParticipant) in EventPerson(participant, name: contactName(of: participant)) }
        let people = EventPeople(organizer: found.organizer.map(person), attendees: (found.attendees ?? []).map(person))
        let meetingLink = MeetingLink.find(in: [found.url?.absoluteString, location, notes])
        return Details(
            account: found.calendar?.source?.title,
            location: location.flatMap { EventLocation.shown($0, rooms: people.rooms, meeting: meetingLink) }, url: found.url, notes: notes,
            repeats: found.recurrenceRules?.first.map { Recurrence($0).summary },
            people: people,
            meetingLink: meetingLink,
            movedFrom: original.flatMap { abs($0.timeIntervalSince(found.startDate)) >= 60 ? $0 : nil }, isChanged: found.isDetached)
    }

    #if os(macOS)
        static let contacts = CNContactStore()

        /// The person's name as it is in Contacts, when they're there and Contacts can be read.
        private static func contactName(of participant: EKParticipant) -> String? {
            guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return nil }
            let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
            guard let contact = try? contacts.unifiedContacts(matching: participant.contactPredicate, keysToFetch: keys).first else { return nil }
            return CNContactFormatter.string(from: contact, style: .fullName)
        }
    #else
        /// The name the calendar gives the person.
        private static func contactName(of participant: EKParticipant) -> String? { nil }
    #endif
}

extension String {
    /// Nil when it's empty.
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}
