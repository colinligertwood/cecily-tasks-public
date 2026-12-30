import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What's in the Trash, putting it back in its list, and deleting it.
@MainActor
struct TrashListTests {
    static let today = LocalDate(2026, 10, 26)
    static let now = today.date(in: .current, hour: 12)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func item(_ title: String, _ bucket: Bucket = .action, under parent: Item? = nil) -> Item {
        let item = Item(title: title, list: bucket)
        context.insert(item)
        item.parent = parent
        return item
    }

    func trash(_ item: Item, daysAgo: Double = 0) {
        Clarifier.file(item, ClarifyOutcome(.trash), today: Self.today)
        item.trashedAt = Self.now.addingTimeInterval(-daysAgo * 86400)
    }

    var all: [Item] { (try? context.fetch(FetchDescriptor<Item>())) ?? [] }

    @Test func theTrashGroupsByWhenEachWasTrashedOrWhereItCameFrom() {
        let today = item("Old receipt", .inbox)
        let yesterday = item("Broken lamp", .someday)
        let earlier = item("Boiler manual", .reference)
        let alsoToday = item("Spare key", .inbox)
        trash(today)
        trash(yesterday, daysAgo: 1)
        trash(earlier, daysAgo: 20)
        trash(alsoToday, daysAgo: 0.01)
        let shown = TrashList.items(all)
        let byDate = TrashList.groups(shown, by: .trashed, today: Self.today, boundary: DayBoundary(), in: .current)
        #expect(byDate.map(\.name) == ["Today", "Yesterday", "Previous 30 Days"])
        #expect(byDate.map { $0.items.map(\.title) } == [["Old receipt", "Spare key"], ["Broken lamp"], ["Boiler manual"]])
        let byList = TrashList.groups(shown, by: .list, today: Self.today, boundary: DayBoundary(), in: .current)
        #expect(byList.map(\.name) == ["Inbox", "Someday", "Notes"])
        #expect(byList.first?.items.map(\.title) == ["Old receipt", "Spare key"])
    }

    @Test(arguments: [Bucket.inbox, .action, .waiting, .someday, .reference])
    func anItemKeepsItsListInTheTrashAndIsPutBackThere(list: Bucket) throws {
        let item = item("Old broadband offer", list)
        let stored = item.bucketRaw
        trash(item)
        #expect(item.list == .trash && item.bucketRaw == stored && item.trashedFromRaw == nil && TrashList.destination(of: item) == list)
        TrashList.putBack(item, at: Self.now)
        #expect(item.list == list && item.trashedAt == nil)
    }

    @Test(arguments: [(nil, Bucket.inbox), ("someday", .someday), ("waiting", .action), ("trash", .inbox)] as [(String?, Bucket)])
    func oneStoredInTheTrashIsPutBackWhereItWasTrashedFrom(from: String?, back: Bucket) {
        let item = item("Old broadband offer")
        item.bucketRaw = Bucket.trash.rawValue
        item.trashedFromRaw = from
        #expect(item.isTrashed && item.list == .trash && TrashList.destination(of: item) == back)
        TrashList.putBack(item, at: Self.now)
        #expect(!item.isTrashed && item.bucketRaw == back.rawValue && item.list == back)
    }

    @Test func trashingAgainKeepsWhenItWasTrashed() {
        let item = item("Old broadband offer", .someday)
        trash(item, daysAgo: 3)
        let trashedAt = item.trashedAt
        Clarifier.file(item, ClarifyOutcome(.trash), today: Self.today)
        #expect(item.bucket == .someday && item.trashedAt == trashedAt)
    }

    @Test func filingItOutOfTheTrashTakesItOut() {
        let item = item("Old broadband offer", .someday)
        trash(item)
        Clarifier.file(item, ClarifyOutcome(.reference), today: Self.today)
        #expect(item.list == .reference && item.trashedAt == nil)
    }

    @Test func undoingTheTrashPutsItBack() throws {
        let item = item("Old broadband offer", .waiting)
        let undo = Clarifier.file(item, ClarifyOutcome(.trash), today: Self.today)
        #expect(Clarifier.undo(undo, in: context))
        #expect(item.list == .waiting && item.trashedAt == nil)
    }

    @Test func aTrashedTaskIsPutBackWithItsSubtasks() {
        let fence = item("Repaint the fence")
        let paint = item("Buy fence paint", under: fence)
        trash(fence)
        #expect(!paint.isListed(today: Self.today, doneSince: nil))
        TrashList.putBack(fence, at: Self.now)
        #expect(paint.bucket == .action && paint.isListed(today: Self.today, doneSince: nil))
    }

    @Test func theTrashIsMostRecentlyTrashedFirstWithSubtasksUnderTheirTask() {
        let older = item("Old broadband offer", .someday)
        let fence = item("Repaint the fence")
        let paint = item("Buy fence paint", under: fence)
        let sand = item("Sand down the old paint", under: fence)
        let skip = item("Hire a skip", under: fence)
        skip.status = .dropped
        _ = item("Book the boiler service")
        trash(older, daysAgo: 5)
        trash(fence, daysAgo: 1)
        sand.sortOrder = 1
        let rows = ListRow.rows(TrashList.items(all), subtasks: .nested)
        #expect(rows.map(\.item.title) == [fence, paint, sand, older].map(\.title))
        #expect(rows.map(\.depth) == [0, 1, 1, 0])
        let off = SubtaskRows(nests: false, standsAlone: true, today: Self.today, doneSince: .distantPast)
        #expect(ListRow.rows(TrashList.items(all), subtasks: off).map(\.item.title) == [fence, older].map(\.title), "what was trashed")
    }

    @Test func whatWasTrashedMoreThan30DaysAgoIsDeletedWithItsSubtasks() throws {
        let old = item("Repaint the fence")
        _ = item("Buy fence paint", under: old)
        let recent = item("Old broadband offer", .someday)
        let kept = item("Book the boiler service")
        trash(old, daysAgo: 31)
        trash(recent, daysAgo: 29)
        try context.save()
        #expect(TrashList.deleteOld(in: context, at: Self.now) == 1)
        try context.save()
        #expect(Set(all.map(\.title)) == [recent.title, kept.title])
    }

    @Test func emptyingTheTrashDeletesEverythingInIt() throws {
        let fence = item("Repaint the fence")
        _ = item("Buy fence paint", under: fence)
        trash(fence)
        trash(item("Old broadband offer", .someday), daysAgo: 10)
        _ = item("Book the boiler service")
        try context.save()
        #expect(TrashList.empty(in: context) == 2)
        try context.save()
        #expect(all.map(\.title) == ["Book the boiler service"])
    }
}
