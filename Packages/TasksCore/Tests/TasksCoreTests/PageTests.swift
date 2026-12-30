import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What the main window's pages do with rows dropped on them and items added on them.
@MainActor
struct PageTests {
    static let today = LocalDate(2026, 11, 17)

    @Test(arguments: [
        (Page.overview, nil), (.agenda, ItemAction.today), (.waiting, .move(.waiting)), (.inbox, .move(.inbox)), (.actions, .move(.action)),
        (.someday, .move(.someday)), (.reference, .move(.reference)), (.meetings, nil), (.journal, nil), (.trash, .trash),
    ])
    func whatADropOnItDoes(page: Page, action: ItemAction?) {
        #expect(page.dropAction == action)
    }

    @Test(arguments: [
        (Page.overview, Bucket.inbox, false), (.agenda, .action, true), (.waiting, .waiting, false), (.inbox, .inbox, false),
        (.actions, .action, false), (.someday, .someday, false), (.reference, .reference, false), (.meetings, .inbox, false),
        (.journal, .inbox, false), (.trash, .inbox, false),
    ])
    func whereANewItemGoes(page: Page, bucket: Bucket, isScheduled: Bool) {
        let place = page.newItemPlace(today: Self.today)
        #expect(place.bucket == bucket)
        #expect(place.scheduled == (isScheduled ? Self.today : nil))
    }

    @Test func actionsApplyOnlyWhereTheyDoSomething() throws {
        let context = try ModelContext.inMemory()
        let open = Item(title: "Call Sam", bucket: .action)
        let trashed = Item(title: "Old", bucket: .action)
        trashed.trashedAt = .now
        context.insert(open)
        context.insert(trashed)
        let applies = { (action: ItemAction, items: [Item]) in action.applies(to: items, today: Self.today, doneSince: nil) }
        #expect(applies(.done, [open]))
        #expect(!applies(.done, [open, trashed]))
        #expect(!applies(.done, []))
        #expect(applies(.move(.someday), [open]))
        #expect(!applies(.move(.action), [open]))
        #expect(!applies(.move(.trash), [open]))
        #expect(applies(.putBack, [trashed]))
        #expect(!applies(.putBack, [open]))
        #expect(!applies(.drop, [open]))
        #expect(!applies(.arrange(.up), [open]))
    }
}
