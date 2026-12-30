import Foundation
import Testing

@testable import TasksCore

struct EventLocationTests {
    static let rooms = [
        EventPerson(name: "Room 4.01", email: "room401@example.com", reply: .accepted, isRoom: true),
        EventPerson(name: "Boardroom", email: "boardroom@example.com", reply: .noResponse, isRoom: true),
    ]
    static let teams = MeetingLink(service: "Teams", url: URL(string: "https://teams.microsoft.com/l/meetup-join/abc")!)

    /// A location, whether the event has a Teams link, and the location shown.
    @Test(
        arguments: [
            ("Room 4.01", true, nil),
            ("Room 4.01; Boardroom", true, nil),
            ("room 4.01 ", true, nil),
            ("Room 4.01; 1 Main Street, Springfield", true, "1 Main Street, Springfield"),
            ("Boardroom, Level 3", true, "Level 3"),
            ("Microsoft Teams Meeting", true, nil),
            ("Room 4.01; Microsoft Teams Meeting", true, nil),
            ("https://teams.microsoft.com/l/meetup-join/abc", true, nil),
            ("Café Nero", true, "Café Nero"),
            ("Zoom Meeting", true, "Zoom Meeting"),
            ("Microsoft Teams Meeting", false, "Microsoft Teams Meeting"),
        ] as [(String, Bool, String?)])
    func roomsAndTheMeetingAreLeftOut(_ location: String, hasMeeting: Bool, _ expected: String?) {
        #expect(EventLocation.shown(location, rooms: Self.rooms, meeting: hasMeeting ? Self.teams : nil) == expected)
    }
}
