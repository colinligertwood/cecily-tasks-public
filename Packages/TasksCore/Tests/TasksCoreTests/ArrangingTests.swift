import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Moving a list's rows from the keyboard: up and down among the rows beside them, into the row
/// above, and out of their task.
@MainActor
struct ArrangingTests {
    let context: ModelContext
    /// A, B and C at the top, with B1, B2 and B3 under B.
    let items: [Item]

    init() throws {
        context = try .inMemory()
        let context = context
        func item(_ title: String, _ order: Int, under parent: Item? = nil) -> Item {
            let item = Item(title: title, list: .action)
            context.insert(item)
            item.parent = parent
            item.sortOrder = Double(order)
            return item
        }
        let b = item("B", 1)
        items = [item("A", 0), b, item("C", 2), item("B1", 0, under: b), item("B2", 1, under: b), item("B3", 2, under: b)]
    }

    var rows: [ListRow] { ListRow.rows(items.sorted(by: Item.inListOrder), subtasks: .nested) }

    /// The rows as an outline: each title after a dash for each level it's nested.
    var outline: [String] { rows.map { String(repeating: "-", count: $0.depth) + $0.item.title } }

    func items(_ titles: [String]) -> [Item] {
        titles.map { title in items.first { $0.title == title }! }
    }

    @Test(
        arguments: [
            (["B"], .up, ["B", "-B1", "-B2", "-B3", "A", "C"]),
            (["A"], .up, nil),
            (["B"], .down, ["A", "C", "B", "-B1", "-B2", "-B3"]),
            (["C"], .down, nil),
            (["B2"], .up, ["A", "B", "-B2", "-B1", "-B3", "C"]),
            (["B2"], .down, ["A", "B", "-B1", "-B3", "-B2", "C"]),
            (["B1"], .up, nil),
            (["B3"], .down, nil),
            (["B1", "B2"], .down, ["A", "B", "-B3", "-B1", "-B2", "C"]),
            (["C"], .intoAbove, ["A", "B", "-B1", "-B2", "-B3", "-C"]),
            (["B2"], .intoAbove, ["A", "B", "-B1", "--B2", "-B3", "C"]),
            (["A"], .intoAbove, nil),
            (["B2"], .outOfTask, ["A", "B", "-B1", "-B3", "B2", "C"]),
            (["B1", "B2"], .outOfTask, ["A", "B", "-B3", "B1", "B2", "C"]),
            (["A"], .outOfTask, nil),
            (["A", "B1"], .up, nil),
        ] as [([String], Arrangement, [String]?)])
    func rowsMove(moving: [String], move: Arrangement, outline expected: [String]?) {
        let before = outline
        #expect(Clarifier.canArrange(items(moving), move, in: rows) == (expected != nil))
        let undo = Clarifier.arrange(items(moving), move, in: rows)
        #expect(outline == expected ?? before)
        if let undo {
            Clarifier.undo(undo, in: context)
            #expect(outline == before, "undone")
        }
    }

    @Test func aSubtaskComesOutUnderItsTasksTask() throws {
        _ = try #require(Clarifier.arrange(items(["B2"]), .intoAbove, in: rows))
        #expect(outline == ["A", "B", "-B1", "--B2", "-B3", "C"])
        _ = try #require(Clarifier.arrange(items(["B2"]), .outOfTask, in: rows))
        #expect(outline == ["A", "B", "-B1", "-B2", "-B3", "C"])
    }

    @Test func aRowAtTheTopComesOutOfItsTaskWhereItIs() throws {
        let outer = Item(title: "House", list: .action)
        context.insert(outer)
        let b = items(["B"])[0]
        b.parent = outer
        let shown = ListRow.rows(items(["A", "B1", "C"]), subtasks: .nested)
        #expect(shown.allSatisfy { !$0.isSubItem })
        _ = try #require(Clarifier.arrange(items(["B1"]), .outOfTask, in: shown))
        #expect(items(["B1"])[0].parent === outer)
        _ = try #require(Clarifier.arrange(items(["B1"]), .outOfTask, in: shown))
        #expect(items(["B1"])[0].parent == nil)
        #expect(!Clarifier.canArrange(items(["B1"]), .outOfTask, in: shown))
        #expect(!Clarifier.canArrange(items(["A"]), .outOfTask, in: shown))
    }

    // MARK: A list in parts

    /// A, B, C and D in that order, in two parts: A and C, and B and D.
    func parts() -> (items: [Item], sections: [[ListRow]]) {
        let made = ["A", "B", "C", "D"].enumerated().map { index, title in
            let item = Item(title: title, list: .action)
            context.insert(item)
            item.sortOrder = Double(index)
            return item
        }
        return (made, [ListRow.rows([made[0], made[2]], subtasks: .nested), ListRow.rows([made[1], made[3]], subtasks: .nested)])
    }

    func order(_ items: [Item]) -> [String] {
        items.sorted(by: Item.inListOrder).map(\.title)
    }

    @Test func aListsOrderHasEachItemOnce() {
        let (items, sections) = parts()
        #expect(ListRow.order(sections + [sections[0]]).map(\.title) == ["A", "B", "C", "D"])
        #expect(order(items) == ["A", "B", "C", "D"])
    }

    /// A move of one of A, B, C and D within its part.
    enum PartMove: Sendable {
        case drop(item: Int, at: Int, part: Int)
        case down(item: Int, part: Int)
    }

    @Test(
        arguments: [
            (PartMove.drop(item: 3, at: 0, part: 1), ["A", "D", "B", "C"]),
            (.drop(item: 1, at: 2, part: 0), ["A", "C", "B", "D"]),
            (.down(item: 0, part: 0), ["B", "C", "A", "D"]),
        ])
    func aRowMovedInOnePartKeepsTheOtherPartsOrder(move: PartMove, expected: [String]) throws {
        let (items, sections) = parts()
        switch move {
        case .drop(let item, let at, let part):
            _ = try #require(Clarifier.place([items[item]], at: at, in: sections[part], of: sections))
        case .down(let item, let part):
            _ = try #require(Clarifier.arrange([items[item]], .down, in: sections[part], order: ListRow.order(sections)))
        }
        #expect(order(items) == expected)
    }

    /// A, with B and C under it, then D; the rows show B and C nested under A.
    func nested() -> (items: [Item], rows: [ListRow]) {
        let made = ["A", "B", "C", "D"].enumerated().map { index, title in
            let item = Item(title: title, list: .action)
            context.insert(item)
            item.sortOrder = Double(index)
            return item
        }
        made[1].parent = made[0]
        made[2].parent = made[0]
        return (made, ListRow.rows(made, subtasks: .nested))
    }

    @Test(arguments: [3, 4])
    func aNestedSubtaskDroppedAmongTheTopRowsComesOutOfItsTask(index: Int) throws {
        let (items, rows) = nested()
        #expect(rows.map(\.depth) == [0, 1, 1, 0])
        let placed = try #require(Clarifier.place([items[1]], at: index, in: rows, of: [rows]))
        #expect(placed.separated && items[1].parent == nil && items[2].parent === items[0])
        let top = items.filter { $0.parent == nil }.sorted(by: Item.inListOrder).map(\.title)
        #expect(top == (index == 3 ? ["A", "B", "D"] : ["A", "D", "B"]))
        Clarifier.undo(placed.undo, in: context)
        #expect(items[1].parent === items[0])
    }

    /// A drop of a subtask of A that leaves it under A.
    struct SubtaskDrop: CustomTestStringConvertible, Sendable {
        let testDescription: String
        /// Which of A, B, C and D the rows show, nested.
        let shown: [Int]
        let moving: Int
        let at: Int
        let inItsTasksOwnList: Bool
    }

    @Test(arguments: [
        SubtaskDrop(testDescription: "among its task's rows", shown: [0, 1, 2, 3], moving: 2, at: 1, inItsTasksOwnList: false),
        SubtaskDrop(testDescription: "shown by itself, among the top rows", shown: [1, 3], moving: 1, at: 2, inItsTasksOwnList: false),
        SubtaskDrop(testDescription: "among the top rows of its task's own list", shown: [0, 1, 2, 3], moving: 1, at: 3, inItsTasksOwnList: true),
    ])
    func aSubtaskPlacedWhereItsTaskIsStaysUnderIt(drop: SubtaskDrop) throws {
        let (items, _) = nested()
        let rows = ListRow.rows(drop.shown.map { items[$0] }, subtasks: .nested)
        let placed = Clarifier.place([items[drop.moving]], at: drop.at, in: rows, of: [rows], project: drop.inItsTasksOwnList ? items[0] : nil)
        #expect(try #require(placed).separated == false && items[drop.moving].parent === items[0])
    }

    @Test(
        arguments: [
            (["B3"], 2, ["A", "B", "-B3", "-B1", "-B2", "C"]),
            (["B1"], 4, ["A", "B", "-B2", "-B1", "-B3", "C"]),
            (["B2", "B3"], 2, ["A", "B", "-B2", "-B3", "-B1", "C"]),
            (["A"], 2, ["B", "-A", "-B1", "-B2", "-B3", "C"]),
            (["C"], 3, ["A", "B", "-B1", "-C", "-B2", "-B3"]),
            (["C", "B3"], 2, ["A", "B", "-C", "-B3", "-B1", "-B2"]),
        ])
    func rowsDroppedAmongATasksSubtasksGoUnderItThere(moving: [String], at index: Int, expected: [String]) throws {
        let before = outline
        let rows = rows
        let placed = try #require(Clarifier.place(items(moving), at: index, in: rows, of: [rows]))
        #expect(!placed.separated)
        #expect(outline == expected)
        Clarifier.undo(placed.undo, in: context)
        #expect(outline == before)
    }

    @Test(arguments: [3, 4])
    func aSubtaskDroppedNextToItselfChangesNothing(index: Int) {
        let rows = rows
        #expect(Clarifier.place(items(["B2"]), at: index, in: rows, of: [rows]) == nil)
    }

    // MARK: Actions' groups

    @Test func aRowDroppedInAnotherContextChangesContext() {
        let calls = Context(name: "Calls")
        let errands = Context(name: "Errands")
        let home = Context(name: "Home")
        [calls, errands, home].forEach(context.insert)
        let item = items(["A"])[0]
        item.contexts = [calls, home]
        #expect(Clarifier.regroup([item], from: .context(calls), to: .context(errands)))
        #expect(Set((item.contexts ?? []).map(\.name)) == ["Errands", "Home"])
        #expect(!Clarifier.regroup([item], from: .context(errands), to: .context(errands)), "already there")
        #expect(Clarifier.regroup([item], from: .context(home), to: .noContext))
        #expect((item.contexts ?? []).isEmpty)
    }

    @Test func aRowDroppedOnAnotherPersonIsForThem() {
        let item = items(["A"])[0]
        item.promisedTo = ["Sam"]
        #expect(Clarifier.regroup([item], from: .noPerson, to: .person("Priya")))
        #expect(item.promisedTo == ["Sam", "Priya"])
        #expect(Clarifier.regroup([item], from: .person("Sam"), to: .person("Jo")))
        #expect(item.promisedTo == ["Priya", "Jo"], "out of the group it came from, into the one it went to")
        #expect(Clarifier.regroup([item], from: .person("Priya"), to: .noPerson))
        #expect(item.promisedTo.isEmpty)
    }

    @Test func aRowDroppedInAnotherAreaOrTaskMovesThere() {
        let home = Area(name: "Home")
        context.insert(home)
        let item = items(["A"])[0]
        let task = items(["B"])[0]
        #expect(Clarifier.regroup([item], from: .noArea, to: .area(home)))
        #expect(item.area === home)
        #expect(Clarifier.regroup([item], from: .area(home), to: .noArea))
        #expect(item.area == nil)
        #expect(Clarifier.regroup([item], from: .noProject, to: .project(task)))
        #expect(item.parent === task)
        #expect(Clarifier.regroup([item], from: .project(task), to: .noProject))
        #expect(item.parent == nil)
    }

    @Test func aRowDroppedInAnotherReferenceGroupTakesItsAreaAndTask() {
        let home = Area(name: "Home")
        context.insert(home)
        let item = items(["A"])[0]
        let task = items(["B"])[0]
        let from = ReferenceGroup(area: nil, project: nil, items: [item]).dropGroup
        let to = ReferenceGroup(area: home, project: task, items: []).dropGroup
        #expect(Clarifier.regroup([item], from: from, to: to))
        #expect(item.area === home && item.parent === task)
        #expect(!Clarifier.regroup([item], from: to, to: DropGroup(id: "a day", headings: [])), "a group with nothing to give")
    }
}
