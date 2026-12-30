import Foundation
import TasksCore

extension ItemDetails {
    /// `item`'s details as a row shows them, with its event's title from the calendars.
    init(showing item: Item, today: LocalDate, listMeeting: UUID? = nil) {
        self.init(
            item: item, today: today, eventTitle: item.calendarEventID.flatMap { CalendarFeed.shared.title(ofSeries: $0) }, listMeeting: listMeeting)
    }
}
