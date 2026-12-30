import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Subtasks start with a copy of their task's details, are listed by themselves, and are done
/// and opened again with it.
@MainActor
struct SubItemTests {
    static let today = LocalDate(2026, 10, 21)
    let context: ModelContext

    init() throws {
        context = try .inMemory(seeded: true)
    }

    func item(_ title: String, _ bucket: Bucket = .action, createdAt: Date = .now) -> Item {
        let item = Item(title: title, list: bucket)
        item.createdAt = createdAt
        context.insert(item)
        return item
    }

    func subItem(of parent: Item, _ title: String) throws -> Item {
        let made = try #require(NewRecord.subtask(of: parent, in: context))
        made.title = title
        return made
    }

    // MARK: Making them

    @Test(arguments: [Bucket.inbox, .action, .waiting, .someday, .reference])
    func aSubtaskStartsWithACopyOfItsTasksDetails(bucket: Bucket) throws {
        let parent = item("Paint the shed", bucket)
        let area = Area(name: "Home")
        context.insert(area)
        let calls = try context.context(named: "Calls")
        parent.area = area
        parent.contexts = [calls]
        parent.scheduledDate = Self.today.storedDate
        parent.scheduledTime = Self.today.date(in: .current, hour: 9)
        parent.dueDate = Self.today.adding(days: 3).storedDate
        parent.timeEstimate = .oneHour
        parent.energy = .high
        parent.waitingOn = "Sam"
        parent.followUpDate = Self.today.adding(days: 2).storedDate
        parent.hideUntil = Self.today.adding(days: 1).storedDate
        parent.body = "Notes"
        parent.isSequential = true
        let child = try subItem(of: parent, "Buy brushes")
        let expected = parent.bucket
        #expect(child.bucket == expected && child.area === area && child.contexts?.map(\.name) == ["Calls"])
        #expect(child.list == (expected == .action ? .waiting : expected), "waiting for Sam, as its task is")
        #expect(child.scheduledDate == parent.scheduledDate && child.scheduledTime == parent.scheduledTime && child.dueDate == parent.dueDate)
        #expect(child.timeEstimate == .oneHour && child.energy == .high && child.waitingOn == "Sam" && child.followUpDate == parent.followUpDate)
        #expect(child.hideUntil == nil && child.body.isEmpty && !child.isSequential && child.repeatRule == nil, "not copied")
        #expect(child.editableFields == ItemField.fields(for: child.list))
        parent.area = nil
        #expect(child.area === area, "a copy, not kept in step")
    }

    @Test func aSubItemOfAReferenceNoteIsANoteAndTheNoteIsntStalled() throws {
        let manual = item("Boiler manual", .reference)
        let page = try subItem(of: manual, "Fault codes")
        #expect(!page.isInActions(today: Self.today) && page.kind == .note && page.list == .reference)
        #expect(manual.status == .open && !manual.isStalled(today: Self.today) && !manual.isInActions(today: Self.today))
    }

    @Test func aTaskInTheTrashGetsNoSubtasks() {
        #expect(NewRecord.subtask(of: item("Trashed", .trash), in: context) == nil)
    }

    @Test func aTaskWithSubtasksIsInActionsAndStalledWithNoneOpen() throws {
        let parent = item("Paint the shed")
        let child = try subItem(of: parent, "Buy brushes")
        #expect(parent.isInActions(today: Self.today) && child.isInActions(today: Self.today) && !parent.isStalled(today: Self.today))
        child.markDone()
        #expect(parent.isInActions(today: Self.today) && parent.isStalled(today: Self.today), "with none left it's stalled")
    }

    // MARK: Done

    @Test func doneTakesTheOpenSubItemsWithIt() throws {
        let parent = item("Paint the shed")
        let open = try subItem(of: parent, "Buy brushes")
        let deeper = try subItem(of: open, "Soft ones")
        let earlier = try subItem(of: parent, "Choose a colour")
        let before = Date(timeIntervalSince1970: 1_000_000)
        earlier.markDone(at: before)
        let now = Date(timeIntervalSince1970: 2_000_000)
        parent.markDone(at: now)
        #expect(parent.status == .done && parent.completedAt == now)
        #expect([open, deeper].allSatisfy { $0.status == .done && $0.completedAt == now }, "at every level")
        #expect(earlier.completedAt == before, "a sub-item already done keeps when it was done")
        #expect(parent.bucket == .action, "done doesn't move an item")
    }

    @Test func reopeningBringsBackTheSubItemsDoneWithIt() throws {
        let parent = item("Paint the shed", .inbox)
        let open = try subItem(of: parent, "Buy brushes")
        let deeper = try subItem(of: open, "Soft ones")
        let earlier = try subItem(of: parent, "Choose a colour")
        earlier.markDone(at: Date(timeIntervalSince1970: 1_000_000))
        parent.markDone(at: Date(timeIntervalSince1970: 2_000_000))
        parent.reopen()
        #expect(parent.status == .open && parent.completedAt == nil && parent.bucket == .inbox)
        #expect([open, deeper].allSatisfy { $0.status == .open && $0.completedAt == nil }, "at every level")
        #expect(earlier.status == .done)
    }

    @Test func reopeningASubItemReopensTheItemsAboveIt() throws {
        let parent = item("Paint the shed")
        let first = try subItem(of: parent, "Buy brushes")
        let deeper = try subItem(of: first, "Soft ones")
        let second = try subItem(of: parent, "Sand the walls")
        parent.markDone()
        deeper.reopen()
        #expect([deeper, first, parent].allSatisfy { $0.status == .open })
        #expect(second.status == .done, "only the one reopened")
    }

    // MARK: Rows

    @Test func aSubtaskIsNestedUnderItsTaskWhenBothAreListed() throws {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let shed = item("Paint the shed", createdAt: start)
        let car = item("Wash the car", createdAt: start.addingTimeInterval(60))
        let sand = try subItem(of: shed, "Sand the walls")
        let brushes = try subItem(of: shed, "Buy brushes")
        brushes.sortOrder = -1
        let soft = try subItem(of: brushes, "Soft ones")
        let rows = ListRow.rows([sand, car, soft, shed, brushes], subtasks: .nested)
        #expect(rows.map(\.item.title) == ["Wash the car", "Paint the shed", "Buy brushes", "Soft ones", "Sand the walls"])
        #expect(rows.map(\.depth) == [0, 0, 1, 2, 1])
        #expect(rows.map(\.isUnderParent) == [false, false, true, true, true])
        #expect(rows.map { $0.under?.title } == [nil, nil, "Paint the shed", "Buy brushes", "Paint the shed"])
    }

    @Test func onlyAnOpenedTaskHasItsSubtasksNestedUnderIt() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        _ = try subItem(of: brushes, "Soft ones")
        let car = item("Wash the car")
        _ = try subItem(of: car, "Buy a sponge")
        var opened = SubtaskRows(nests: false, standsAlone: false, today: Self.today, doneSince: .distantPast)
        opened.opensTask = { $0.title == "Paint the shed" }
        let rows = ListRow.rows([shed, car], subtasks: opened)
        #expect(rows.map(\.item.title) == ["Paint the shed", "Buy brushes", "Wash the car"], "a subtask with subtasks of its own is folded")
        #expect(rows.map(\.depth) == [0, 1, 0])
    }

    @Test func aRowSaysWhetherTheListHasSubtasksToShowUnderIt() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        let car = item("Wash the car")
        let sponge = try subItem(of: car, "Buy a sponge")
        let yesterday = Date(timeIntervalSince1970: 1_000_000)
        sponge.markDone(at: yesterday)
        let walk = item("Walk the dog")
        let today = Calendar.current.startOfDay(for: yesterday.addingTimeInterval(86_400))
        var folded = SubtaskRows(nests: false, standsAlone: false, today: Self.today, doneSince: today)
        folded.opensTask = { _ in false }
        let rows = ListRow.rows([shed, car, walk], subtasks: folded)
        #expect(rows.map(\.item.title) == ["Paint the shed", "Wash the car", "Walk the dog"])
        #expect(rows.map(\.hasSubtasks) == [true, false, false], "a subtask done before the day it shows from isn't one to show")
        brushes.markDone(at: today.addingTimeInterval(60))
        #expect(ListRow.rows([shed], subtasks: folded).map(\.hasSubtasks) == [true], "one done since then is")
    }

    @Test func aFilterKeepsTopRowsWithEverythingNestedUnderThem() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        _ = try subItem(of: brushes, "Soft ones")
        let car = item("Wash the car")
        let sponge = try subItem(of: car, "Buy a sponge")
        let rows = ListRow.rows([shed, brushes, car, sponge], subtasks: .nested) { $0.title != "Wash the car" && $0.title != "Buy brushes" }
        #expect(rows.map(\.item.title) == ["Paint the shed", "Buy brushes", "Soft ones"], "only the top rows are filtered")
        let alone = ListRow.rows([brushes, sponge], subtasks: .nested) { $0.title != "Buy a sponge" }
        #expect(alone.map(\.item.title) == ["Buy brushes", "Soft ones"], "a subtask at the top is filtered itself")
    }

    @Test func aTaskShowsEverySubtaskUnderItWhateverListItsIn() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        let soft = try subItem(of: brushes, "Soft ones")
        soft.bucket = .someday
        let rows = ListRow.rows([shed], subtasks: .nested)
        #expect(rows.map(\.item.title) == ["Paint the shed", "Buy brushes", "Soft ones"])
        #expect(rows.map(\.depth) == [0, 1, 2])
        #expect(rows.map(\.isUnderParent) == [false, true, true])
    }

    @Test func withoutSubtasksATaskShowsAloneAndASubtaskOnlyWhereItsTaskIsnt() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        let car = item("Wash the car")
        let off = SubtaskRows(nests: false, standsAlone: true, today: Self.today, doneSince: .distantPast)
        #expect(ListRow.rows([shed, brushes, car], subtasks: off).map(\.item.title) == ["Paint the shed", "Wash the car"], "its task shows it")
        #expect(ListRow.rows([brushes, car], subtasks: off).map(\.item.title) == ["Buy brushes", "Wash the car"], "its task isn't listed")
        let notAlone = SubtaskRows(nests: false, standsAlone: false, today: Self.today, doneSince: .distantPast)
        #expect(ListRow.rows([brushes, car], subtasks: notAlone).map(\.item.title) == ["Wash the car"], "a list that shows tasks only")
    }

    @Test func flatRowsShowEveryItemByItselfWithLaterStepsOfATaskDoneOneAtATimeDimmed() throws {
        let shed = item("Paint the shed")
        shed.isSequential = true
        let brushes = try subItem(of: shed, "Buy brushes")
        brushes.sortOrder = 0
        let sand = try subItem(of: shed, "Sand the walls")
        sand.sortOrder = 1
        let tape = try subItem(of: sand, "Tape the windows")
        let rows = ListRow.rows([sand, shed, brushes, tape], subtasks: .flat(today: Self.today, doneSince: .distantPast))
        #expect(rows.map(\.item.title) == ["Sand the walls", "Paint the shed", "Buy brushes", "Tape the windows"])
        #expect(rows.allSatisfy { $0.depth == 0 && $0.under == nil })
        #expect(rows.map(\.isDimmed) == [true, false, false, true], "a step under a later one waits too")
    }

    @Test func doneSubtasksStayInPlaceAndTrashedDroppedAndHiddenOnesDont() throws {
        let shed = item("Paint the shed")
        let brushes = try subItem(of: shed, "Buy brushes")
        brushes.markDone()
        let skip = try subItem(of: shed, "Hire a skip")
        skip.status = .dropped
        let tarp = try subItem(of: shed, "Buy a tarp")
        tarp.trashedAt = .now
        let later = try subItem(of: shed, "Varnish")
        later.hideUntil = Self.today.adding(days: 3).storedDate
        later.sortOrder = 9
        let on = SubtaskRows(nests: true, standsAlone: true, today: Self.today, doneSince: .distantPast)
        #expect(ListRow.rows([shed], subtasks: on).map(\.item.title) == ["Paint the shed", "Buy brushes"])
        let hiddenToo = SubtaskRows(nests: true, standsAlone: true, today: Self.today, doneSince: .distantPast, showsHidden: true)
        #expect(ListRow.rows([shed], subtasks: hiddenToo).map(\.item.title) == ["Paint the shed", "Buy brushes", "Varnish"])
    }

    @Test func aSubtaskDoneBeforeTheDayStartedLeavesTheList() throws {
        let dayStart = Date(timeIntervalSince1970: 2_000_000)
        let shed = item("Paint the shed")
        try subItem(of: shed, "Buy brushes").markDone(at: dayStart.addingTimeInterval(-60))
        try subItem(of: shed, "Sand the walls").markDone(at: dayStart.addingTimeInterval(60))
        _ = try subItem(of: shed, "Prime them")
        let today = SubtaskRows(nests: true, standsAlone: true, today: Self.today, doneSince: dayStart)
        #expect(ListRow.rows([shed], subtasks: today).map(\.item.title) == ["Paint the shed", "Sand the walls", "Prime them"])
        #expect(shed.subItemCount?.done == 2, "its progress still counts it")
    }

    @Test func theCountIsDoneOfAllButTrashedAndDropped() throws {
        let shed = item("Paint the shed")
        #expect(shed.subItemCount == nil)
        try subItem(of: shed, "Buy brushes").markDone()
        _ = try subItem(of: shed, "Sand the walls")
        try subItem(of: shed, "Ask about a ladder").trashedAt = .now
        try subItem(of: shed, "Hire a sprayer").status = .dropped
        let brushes = try #require(shed.children?.first { $0.title == "Buy brushes" })
        _ = try subItem(of: brushes, "Soft ones")
        #expect(shed.subItemCount.map { [$0.done, $0.total] } == [1, 2])
    }
}
