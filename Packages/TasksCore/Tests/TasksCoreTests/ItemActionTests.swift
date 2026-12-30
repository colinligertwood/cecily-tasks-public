import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What the menus call each action on the items it acts on.
@MainActor
struct ItemActionTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func item(_ bucket: Bucket = .action, _ status: ItemStatus = .open) -> Item {
        let item = Item(title: "Call Sam", bucket: bucket)
        item.status = status
        context.insert(item)
        return item
    }

    @Test func doneIsMarkAsNotDoneOnlyWhenEveryOneThatCanBeDoneIs() {
        let done = item(.action, .done)
        let open = item()
        let note = item(.reference)
        #expect(ItemAction.done.name(for: [open]) == "Mark as Done")
        #expect(ItemAction.done.name(for: [done, open]) == "Mark as Done")
        #expect(ItemAction.done.name(for: [done, note]) == "Mark as Not Done")
        #expect(ItemAction.done.name(for: [note]) == "Mark as Done")
    }

    @Test func movingToWaitingAsksWhoWhenSomeoneIsntNamed() {
        let named = item()
        named.waitingOn = "Sam"
        #expect(ItemAction.move(.waiting).name(for: [named]) == "Move to Waiting")
        #expect(ItemAction.move(.waiting).name(for: [named, item()]) == "Move to Waiting…")
        #expect(ItemAction.move(.someday).name(for: [item()]) == "Move to Someday")
    }

    @Test func theMenusOwnWords() {
        #expect(ItemAction.drop.name(for: []) == "Drop Task")
        #expect(ItemAction.trash.name(for: []) == "Move to Trash")
        #expect(Raisings.markName(isRaised: false) == "Mark as Raised")
        #expect(Raisings.markName(isRaised: true) == "Mark as Not Raised")
    }
}
