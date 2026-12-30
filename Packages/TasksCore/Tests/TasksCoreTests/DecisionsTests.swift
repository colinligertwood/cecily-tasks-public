import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Decisions about tasks and making subtasks by dragging, each undone exactly.
@MainActor
struct DecisionsTests {
    static let today = LocalDate(2026, 10, 21)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func project(_ title: String = "Kitchen") -> Item {
        context.insertProject(title)
    }

    func item(_ title: String, _ bucket: Bucket = .action, in project: Item? = nil) -> Item {
        let item = Item(title: title, list: bucket)
        context.insert(item)
        item.parent = project
        return item
    }

    // MARK: Projects

    @Test func aProjectGoesToSomedayAndBack() throws {
        let project = project()
        try context.save()
        let undo = try #require(Clarifier.moveToSomeday(project))
        #expect(project.bucket == .someday && !project.isActive)
        #expect(Clarifier.moveToSomeday(project) == nil, "no change")
        #expect(Clarifier.undo(undo, in: context))
        #expect(project.isActive)
        #expect(Clarifier.moveToSomeday(item("In the trash", .trash)) == nil)
    }

    @Test func aDroppedProjectKeepsItsItems() throws {
        let project = project()
        let action = item("Measure", in: project)
        try context.save()
        let undo = try #require(Clarifier.drop(project))
        #expect(project.status == .dropped && project.completedAt != nil && action.status == .open)
        #expect(!action.isListed(today: Self.today, doneSince: nil))
        Clarifier.undo(undo, in: context)
        #expect(project.isActive && project.completedAt == nil)
    }

    @Test func anItemIsHiddenAndShownAgain() throws {
        let project = project()
        let undo = try #require(Clarifier.hide(project, until: Self.today.adding(days: 3)))
        #expect(project.isHidden(today: Self.today))
        #expect(Clarifier.hide(project, until: Self.today.adding(days: 3)) == nil)
        Clarifier.undo(undo, in: context)
        #expect(project.hideUntil == nil)
    }

    /// Kitchen, with Measure under it; Garden; Paint the shed, with Order tiles under it and
    /// Choose a colour under that; Wash the car; Two levels, with one subtask; and Deep, with
    /// `Item.deepestSubItem` levels under it, named Level 1 and on down.
    func tasks() throws -> [String: Item] {
        let kitchen = project()
        var made = ["Kitchen": kitchen, "Measure": item("Measure", in: kitchen), "Garden": project("Garden")]
        let shed = item("Paint the shed")
        let tiles = try #require(NewRecord.subtask(of: shed, in: context))
        made["Paint the shed"] = shed
        made["Order tiles"] = tiles
        let colour = try #require(NewRecord.subtask(of: tiles, in: context))
        made["Choose a colour"] = colour
        made["Wash the car"] = item("Wash the car")
        let twoLevels = item("Two levels")
        _ = try #require(NewRecord.subtask(of: twoLevels, in: context))
        made["Two levels"] = twoLevels
        var below = item("Deep")
        made["Deep"] = below
        for level in 1...Item.deepestSubItem {
            below = try #require(NewRecord.subtask(of: below, in: context))
            made["Level \(level)"] = below
        }
        return made
    }

    @Test(
        arguments: [
            ("Garden", "Kitchen", true),
            ("Garden", "Measure", true),
            ("Kitchen", "Measure", false),
            ("Paint the shed", "Paint the shed", false),
            ("Paint the shed", "Choose a colour", false),
            ("Order tiles", "Paint the shed", false),
            ("Wash the car", "Order tiles", true),
            ("Paint the shed", "Wash the car", true),
            ("Order tiles", "Wash the car", true),
            ("Deep", "Kitchen", false),
            ("Two levels", "Level \(Item.deepestSubItem - 2)", true),
            ("Two levels", "Level \(Item.deepestSubItem - 1)", false),
        ])
    func aTaskGoesUnderAnotherButNeverUnderItselfItsOwnOrTooDeep(task: String, under: String, can: Bool) throws {
        let tasks = try tasks()
        let (moving, target) = (try #require(tasks[task]), try #require(tasks[under]))
        #expect(Clarifier.canMake(moving, aSubItemOf: target) == can)
        let before = moving.parent
        moving.setProject(target)
        #expect(moving.parent === (can ? target : before))
    }

    @Test func subtasksGoNoDeeperThanTheLimit() throws {
        let tasks = try tasks()
        let shed = try #require(tasks["Paint the shed"])
        let colour = try #require(tasks["Choose a colour"])
        #expect(Clarifier.makeSubItems([shed], of: colour) == nil)
        #expect(colour.depth == 2 && shed.subItemLevels == 2)
        let deepest = try #require(tasks["Level \(Item.deepestSubItem)"])
        #expect(deepest.depth == Item.deepestSubItem && NewRecord.subtask(of: deepest, in: context) == nil)
        colour.setProject(nil)
        #expect(colour.parent == nil && colour.project == nil)
    }

    @Test func placingRowsInATasksSubtasksTakesThemIn() throws {
        let project = project()
        let first = item("First", in: project)
        let loose = item("Loose")
        let step = item("Step")
        step.parent = first
        let placed = try #require(Clarifier.place([loose, step], among: [first], before: nil, in: project))
        #expect(!placed.separated && loose.parent === project && step.parent === project)
        Clarifier.undo(placed.undo, in: context)
        #expect(loose.parent == nil && step.parent === first)
        _ = Clarifier.place([step], among: [loose], before: loose)
        #expect(step.parent === first, "a list that isn't a task's subtasks leaves it under its task")
    }

    // MARK: Sub-items by dragging

    @Test func draggedItemsGoUnderTheirItemInOrderAndKeepTheirDetails() throws {
        let other = project("Garden")
        let parent = item("Paint the shed")
        let existing = try #require(NewRecord.subtask(of: parent, in: context))
        let first = item("Buy brushes", .inbox, in: other)
        let second = item("Sand the walls")
        try context.save()
        let undo = try #require(Clarifier.makeSubItems([first, second], of: parent))
        #expect(undo.title == "2 items")
        #expect(first.parent === parent && second.parent === parent)
        #expect(existing.sortOrder < first.sortOrder && first.sortOrder < second.sortOrder)
        #expect(first.bucket == .inbox && first.project === parent, "it keeps its own details")
        Clarifier.undo(undo, in: context)
        #expect(first.parent === other && second.parent == nil && existing.parent === parent)
    }

    @Test func droppedBetweenSubItemsGoesThere() throws {
        let parent = item("Paint the shed")
        let first = try #require(NewRecord.subtask(of: parent, in: context))
        first.title = "Buy brushes"
        let second = try #require(NewRecord.subtask(of: parent, in: context))
        second.title = "Sand the walls"
        let loose = item("Choose a colour")
        try context.save()
        let undo = try #require(Clarifier.makeSubItems([loose], of: parent, before: second))
        let order = { (parent.children ?? []).sorted { $0.sortOrder < $1.sortOrder }.map(\.title) }
        #expect(order() == ["Buy brushes", "Choose a colour", "Sand the walls"])
        Clarifier.undo(undo, in: context)
        #expect(order() == ["Buy brushes", "Sand the walls"] && loose.parent == nil)
    }

    @Test func aSubItemMovesAmongItsItemsOwn() throws {
        let parent = item("Paint the shed")
        let first = try #require(NewRecord.subtask(of: parent, in: context))
        first.title = "Buy brushes"
        let second = try #require(NewRecord.subtask(of: parent, in: context))
        second.title = "Sand the walls"
        _ = try #require(Clarifier.makeSubItems([second], of: parent, before: first))
        #expect((parent.children ?? []).sorted { $0.sortOrder < $1.sortOrder }.map(\.title) == ["Sand the walls", "Buy brushes"])
        #expect(Clarifier.makeSubItems([first], of: parent, before: first) == nil, "before itself changes nothing")
    }

    @Test func rowsDroppedBetweenRowsGoBeforeTheNextItem() throws {
        let shed = item("Paint the shed")
        let brushes = try #require(NewRecord.subtask(of: shed, in: context))
        let sand = try #require(NewRecord.subtask(of: shed, in: context))
        let car = item("Wash the car")
        let rows = ListRow.rows([shed, car, brushes], subtasks: .nested)
        #expect(rows.map(\.item.id) == [shed.id, brushes.id, sand.id, car.id])
        #expect(ListRow.nextItem(in: rows, at: 0) === shed)
        #expect(ListRow.nextItem(in: rows, at: 1) === car, "nested rows are skipped")
        #expect(ListRow.nextItem(in: rows, at: 4) == nil)
    }

    func list(_ titles: [String]) -> [Item] {
        titles.enumerated().map { index, title in
            let made = item(title)
            made.sortOrder = Double(index)
            return made
        }
    }

    @Test(
        arguments: [
            (["C"], "A", ["C", "A", "B"]),
            (["A"], nil, ["B", "C", "A"]),
            (["A"], "C", ["B", "A", "C"]),
            (["A", "C"], "B", ["A", "C", "B"]),
        ] as [([String], String?, [String])])
    func itemsArePlacedWhereTheyreDropped(moving: [String], before: String?, order: [String]) throws {
        let items = list(["A", "B", "C"])
        let byTitle = Dictionary(uniqueKeysWithValues: items.map { ($0.title, $0) })
        let placed = try #require(
            Clarifier.place(moving.map { byTitle[$0]! }, among: items, before: before.map { byTitle[$0]! }))
        #expect(!placed.separated)
        #expect(items.sorted(by: Item.inListOrder).map(\.title) == order)
    }

    @Test func placingWhereItAlreadyIsChangesNothing() {
        let items = list(["A", "B", "C"])
        #expect(Clarifier.place([items[0]], among: items, before: items[1]) == nil)
        #expect(Clarifier.place([items[1]], among: items, before: items[1]) == nil)
    }

    @Test func aSubtaskPlacedAmongAListsItemsStaysUnderItsTask() throws {
        let items = list(["A", "B"])
        let child = item("Buy brushes")
        _ = Clarifier.makeSubItems([child], of: items[0])
        try context.save()
        let placed = try #require(Clarifier.place([child], among: items, before: items[1]))
        #expect(!placed.separated && child.parent === items[0])
        #expect((items + [child]).sorted(by: Item.inListOrder).map(\.title) == ["A", "Buy brushes", "B"])
        Clarifier.undo(placed.undo, in: context)
        #expect(child.parent === items[0])
        #expect(items.sorted(by: Item.inListOrder).map(\.title) == ["A", "B"])
    }

    @Test func newItemsGoAtTheTopAndNeverMovedOnesAreNewestFirst() {
        let older = item("Older")
        older.createdAt = Date(timeIntervalSince1970: 1_000_000)
        let newer = item("Newer")
        newer.createdAt = Date(timeIntervalSince1970: 2_000_000)
        let made = NewRecord.item(in: .action, in: context)
        made.title = "Made"
        #expect([older, made, newer].sorted(by: Item.inListOrder).map(\.title) == ["Made", "Newer", "Older"])
    }

}
