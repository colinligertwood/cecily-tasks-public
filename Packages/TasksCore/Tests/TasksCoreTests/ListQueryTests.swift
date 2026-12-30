import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Each list's query, against an item in each list in each state.
@MainActor
struct ListQueryTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
        for bucket in [Bucket.inbox, .action, .someday, .reference] {
            for status in [ItemStatus.open, .done, .dropped] { add("\(bucket.rawValue) \(status.rawValue)", bucket, status) }
            add("\(bucket.rawValue) trashed", bucket, .open).trashedAt = .now
        }
        add("waiting open", .action, .open).waitingOn = "Sam"
        add("waiting dropped", .action, .dropped).waitingOn = "Sam"
        let trashed = add("waiting trashed", .action, .open)
        trashed.waitingOn = "Sam"
        trashed.trashedAt = .now
    }

    @discardableResult
    func add(_ title: String, _ bucket: Bucket, _ status: ItemStatus) -> Item {
        let item = Item(title: title, bucket: bucket)
        item.status = status
        context.insert(item)
        return item
    }

    enum Query: String, CaseIterable, Sendable {
        case inbox, inboxOpen, actions, waiting, waitingForSomeone, someday, reference, openNotes, timeline

        var predicate: Predicate<Item> {
            switch self {
            case .inbox: InboxList.items
            case .inboxOpen: InboxList.open
            case .actions: ActionsList.items
            case .waiting: WaitingList.items
            case .waitingForSomeone: WaitingList.waitingForSomeone
            case .someday: SomedayList.items
            case .reference: ReferenceList.items
            case .openNotes: ReferenceList.openNotes
            case .timeline: Timeline.items
            }
        }
    }

    @Test(arguments: [
        (Query.inbox, ["inbox done", "inbox open"]),
        (.inboxOpen, ["inbox open"]),
        (.actions, ["action done", "action open", "waiting open"]),
        (.waiting, ["waiting open"]),
        (.waitingForSomeone, ["waiting dropped", "waiting open"]),
        (.someday, ["someday done", "someday open"]),
        (.reference, ["reference done", "reference open"]),
        (.openNotes, ["reference open"]),
        (
            .timeline,
            [
                "action done", "action open", "inbox done", "inbox open", "reference done", "reference open", "someday done", "someday open",
                "waiting open",
            ]
        ),
    ])
    func findsItsItems(query: Query, expected: [String]) throws {
        let found = try context.fetch(FetchDescriptor<Item>(predicate: query.predicate)).map(\.title).sorted()
        #expect(found == expected)
    }
}
