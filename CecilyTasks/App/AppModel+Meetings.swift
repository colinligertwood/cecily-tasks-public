import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Links `note` to the calendar event series `seriesID`, or with nil unlinks the series, as a
    /// decision that can be undone.
    func linkMeeting(_ note: Item?, to seriesID: String) {
        if let note { hold([note]) }
        record(AgendaEvents.link(note, to: seriesID, in: context), named: note == nil ? "Unlink Event" : "Link Event")
    }

    /// Makes an item in Notes for the event, named like it and linked to it, and opens it unless
    /// `opening` is false.
    @discardableResult
    func newEventItem(for event: CalendarEvent, opening: Bool = true) -> Item {
        let made = AgendaEvents.newMeetingNote(for: event, in: context)
        record(made.undo, named: "New Item")
        if opening { open(Opened.item(made.note.id)) }
        return made.note
    }
}
