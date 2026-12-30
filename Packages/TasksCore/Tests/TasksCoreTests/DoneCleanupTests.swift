import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Choosing the done items Clear Done Items… moves to the Trash.
@MainActor
struct DoneCleanupTests {
    static let now = Date(timeIntervalSince1970: 1_794_225_600)  // 2026-11-09 12:00 UTC
    let context = ModelContext(try! TasksSchema.container(at: nil))

    func item(_ title: String, under parent: Item? = nil, done daysAgo: Int? = nil, _ change: (Item) -> Void = { _ in }) -> Item {
        let item = Item(title: title, bucket: .action)
        context.insert(item)
        item.parent = parent
        if let daysAgo {
            item.status = .done
            item.completedAt = Self.now.addingTimeInterval(Double(-daysAgo) * 86_400)
        }
        change(item)
        return item
    }

    var all: [Item] { try! context.fetch(FetchDescriptor<Item>()) }

    var cutoff: Date { Self.now.addingTimeInterval(-30 * 86_400) }

    @Test func takesTasksDoneBeforeTheCutoff() {
        let old = item("Old", done: 40)
        _ = item("Recent", done: 3)
        _ = item("Open")
        _ = item("Trashed", done: 40) { $0.trashedAt = Self.now }
        _ = item("Note", done: 40) { $0.bucket = .reference }
        #expect(DoneCleanup.items(all, doneBefore: cutoff).map(\.title) == [old.title])
    }

    @Test func subtasksGoWithTheirTaskAndStayUnderAnOpenOne() {
        let task = item("Done task", done: 40)
        _ = item("Its subtask", under: task, done: 41)
        let open = item("Open task")
        _ = item("Open task's subtask", under: open, done: 40)
        let taken = DoneCleanup.items(all, doneBefore: cutoff)
        #expect(taken.map(\.title) == ["Done task"])
        #expect(DoneCleanup.count(taken) == 2)
    }

    @Test func aDoneTaskWithAnOpenSubtaskStays() {
        let task = item("Done task", done: 40)
        let sub = item("Its subtask", under: task, done: 40)
        _ = item("Added since", under: sub)
        let trashed = item("Done with a trashed subtask", done: 40)
        _ = item("Trashed subtask", under: trashed) { $0.trashedAt = Self.now }
        #expect(DoneCleanup.items(all, doneBefore: cutoff).map(\.title) == [trashed.title])
    }

    @Test func anyTimeTakesWhatWasDoneToday() {
        _ = item("Today", done: 0)
        #expect(DoneCleanup.items(all, doneBefore: nil).map(\.title) == ["Today"])
    }

    @Test(arguments: [
        (DoneAge.month, "2026-10-09"),
        (.sixMonths, "2026-05-09"),
        (.year, "2025-11-09"),
    ])
    func countsBackByCalendar(_ age: DoneAge, day: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let cutoff = try #require(age.cutoff(from: Self.now, in: calendar))
        #expect(cutoff.formatted(.iso8601.year().month().day()) == day)
        #expect(DoneAge.anyTime.cutoff(from: Self.now, in: calendar) == nil)
    }
}
