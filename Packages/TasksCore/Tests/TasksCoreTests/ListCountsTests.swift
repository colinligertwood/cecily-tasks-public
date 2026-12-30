import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// How many items each list has, for the sidebar.
@MainActor
struct ListCountsTests {
    static let today = LocalDate(2026, 10, 27)
    let context = ModelContext(try! TasksSchema.container(at: nil))

    func item(_ bucket: Bucket, under parent: Item? = nil, _ change: (Item) -> Void = { _ in }) -> Item {
        let item = Item(title: "Item", bucket: bucket)
        context.insert(item)
        item.parent = parent
        change(item)
        return item
    }

    @Test func eachListCountsWhatItShows() {
        _ = item(.inbox)
        let task = item(.action)
        _ = item(.action, under: task)
        _ = item(.action) { $0.setDay(Self.today, for: .scheduled) }
        _ = item(.action) { $0.waitingOn = "Sam" }
        _ = item(.action) { $0.status = .done }
        _ = item(.someday)
        let note = item(.reference)
        _ = item(.inbox, under: note)
        _ = item(.reference) { $0.trashedAt = .now }
        let counts = ListCounts(try! context.fetch(FetchDescriptor<Item>()), today: Self.today)
        #expect(counts.inbox == 2, "a subtask in the Inbox counts by itself")
        #expect(counts.actions == 3, "a task counts, one waiting too, but not its subtasks or a done item")
        #expect(counts.waiting == 1)
        #expect(counts.today == 1, "only what's on Today")
        #expect(counts.someday == 1)
        #expect(counts.reference == 1)
        #expect(counts.trash == 1)
    }

    @Test func overdueIsWhatsPastItsDueDate() {
        _ = item(.action) { $0.setDay(Self.today, for: .due) }
        _ = item(.action) { $0.setDay(Self.today.adding(days: -1), for: .scheduled) }
        _ = item(.action) {
            $0.waitingOn = "Sam"
            $0.setDay(Self.today.adding(days: -1), for: .followUp)
        }
        var counts = ListCounts(try! context.fetch(FetchDescriptor<Item>()), today: Self.today)
        #expect(counts.overdue == 0, "not what's due today, past its scheduled day, or to follow up")
        _ = item(.action) { $0.setDay(Self.today.adding(days: -1), for: .due) }
        _ = item(.action) {
            $0.setDay(Self.today.adding(days: -2), for: .due)
            $0.status = .done
        }
        counts = ListCounts(try! context.fetch(FetchDescriptor<Item>()), today: Self.today)
        #expect(counts.overdue == 1, "not one that's done")
    }
}
