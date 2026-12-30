import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What an open item lists below its notes: its subtasks, or a meeting's tasks.
@MainActor
struct SubItemListTests {
    let context: ModelContext
    let task: Item
    let now = Date.now

    init() throws {
        context = try .inMemory()
        task = Item(title: "Move house", bucket: .action)
        context.insert(task)
    }

    /// A subtask of `task`, made `minutesAgo` before now, in place `order`.
    @discardableResult
    func subtask(_ title: String, order: Double, minutesAgo: Double, _ status: ItemStatus = .open, doneDaysAgo: Double? = nil) -> Item {
        let item = Item(title: title, bucket: .action)
        context.insert(item)
        item.parent = task
        item.sortOrder = order
        item.createdAt = now.addingTimeInterval(-minutesAgo * 60)
        item.status = status
        if let doneDaysAgo { item.completedAt = now.addingTimeInterval(-doneDaysAgo * 86400) }
        return item
    }

    @Test func aTasksSubtasksInTheirOrderLeavingOutDroppedTrashedAndOldDone() {
        subtask("Pack", order: 1, minutesAgo: 30)
        subtask("Book van", order: 0, minutesAgo: 10)
        subtask("Old", order: 2, minutesAgo: 60, .done, doneDaysAgo: 3)
        subtask("Today", order: 3, minutesAgo: 50, .done, doneDaysAgo: 0)
        subtask("Dropped", order: 4, minutesAgo: 40, .dropped)
        subtask("Trashed", order: 5, minutesAgo: 20).trashedAt = now
        let doneSince = now.addingTimeInterval(-3600)
        let list = SubItemList(task.children ?? [], under: task, order: .list, showsAllDone: false, doneSince: doneSince)
        #expect(list.items.map(\.title) == ["Book van", "Pack", "Today"])
        #expect(list.rows.allSatisfy { $0.under === task })
        #expect((list.total, list.open, list.hasOlder) == (4, 2, true))

        let all = SubItemList(task.children ?? [], under: task, order: .list, showsAllDone: true, doneSince: doneSince)
        #expect(all.items.map(\.title) == ["Book van", "Pack", "Old", "Today"])
        #expect(all.hasOlder)
    }

    @Test func aMeetingsTasksInTheOrderTheyWereMade() {
        subtask("Pack", order: 1, minutesAgo: 30)
        subtask("Book van", order: 0, minutesAgo: 10)
        let list = SubItemList(task.children ?? [], order: .made, showsAllDone: false, doneSince: nil)
        #expect(list.items.map(\.title) == ["Pack", "Book van"])
        #expect(list.rows.allSatisfy { $0.under == nil })
        #expect(!list.hasOlder)
    }
}
