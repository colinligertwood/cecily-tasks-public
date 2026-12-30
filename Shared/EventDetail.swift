import Foundation
import TasksCore

/// One of an event's details, as the Mac's event inspector and the iPhone's Details list them, in
/// order: when it is, how it moved and repeats, its location, rooms and link, its calendar, and the
/// meeting note it's linked to. A detail it doesn't have is left out.
enum EventDetail: Hashable, Identifiable {
    case when
    case movedFrom(Date)
    /// How it repeats, and whether this one was changed by itself, apart from the others.
    case repeats(String, changedAlone: Bool)
    case location(String)
    case room(Int, String)
    case link(URL)
    case calendar
    /// The meeting's note, for an event its calendar identifies.
    case meeting

    var id: Self { self }

    /// `event`'s details, in order, from what its calendar has on it.
    static func all(of event: CalendarEvent, _ details: CalendarFeed.Details?) -> [EventDetail] {
        var all: [EventDetail] = [.when]
        if let moved = details?.movedFrom { all.append(.movedFrom(moved)) }
        if let repeats = details?.repeats {
            all.append(.repeats(repeats, changedAlone: details?.movedFrom == nil && details?.isChanged == true))
        }
        if let location = details?.location { all.append(.location(location)) }
        all += (details?.people.rooms ?? []).enumerated().map { .room($0.offset, $0.element.displayName) }
        if let link = details?.url, link != details?.meetingLink?.url { all.append(.link(link)) }
        all.append(.calendar)
        if !event.seriesID.isEmpty { all.append(.meeting) }
        return all
    }

    var name: String {
        switch self {
        case .when: "When"
        case .movedFrom: "Moved From"
        case .repeats: "Repeats"
        case .location: "Location"
        case .room: "Room"
        case .link: "Link"
        case .calendar: "Calendar"
        case .meeting: "Meeting"
        }
    }

    var symbol: String {
        switch self {
        case .when: "clock"
        case .movedFrom: "clock.arrow.circlepath"
        case .repeats: "repeat"
        case .location: "mappin.and.ellipse"
        case .room: "door.left.hand.closed"
        case .link: "link"
        case .calendar: "calendar"
        case .meeting: Page.meetings.symbol
        }
    }

    /// Said under how a repeating event repeats when this one was changed in Calendar by itself.
    static let changedAlone = "This one was changed on its own"

    /// The day and time an event moved from: "Thu 29 Oct, 10:00".
    static let dayAndTime = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
}
