import AppKit
import Testing

@testable import CecilyTasks

/// How a row's tags are placed on their line.
@MainActor
struct TagPlacementTests {
    @Test func tagsLeftOutForWantOfRoomShowOnceThereIsRoom() {
        let tags = [TagButton(symbol: "person", text: "for Alex", color: .secondaryLabelColor, help: nil, action: nil)]
        TagMetrics.place([tags], left: 0, top: 0, room: 0)
        #expect(tags.allSatisfy { $0.isHidden }, "with no room, they're left out")
        TagMetrics.place([tags], left: 0, top: 0, room: 400)
        #expect(!tags.contains { $0.isHidden }, "with room, they show again")
    }
}
