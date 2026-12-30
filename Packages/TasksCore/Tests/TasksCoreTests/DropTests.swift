import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What dropping rows does, and what its step to undo is called.
@MainActor
struct DropTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func items(_ titles: [String]) -> [Item] {
        titles.enumerated().map { index, title in
            let item = Item(title: title, bucket: .action)
            item.sortOrder = Double(index)
            context.insert(item)
            return item
        }
    }

    func titles(_ items: [Item]) -> [String] { items.sorted(by: Item.inListOrder).map(\.title) }

    @Test func aDropBetweenRowsMovesThemThere() throws {
        let items = items(["A", "B", "C"])
        let rows = items.map { ListRow(item: $0) }
        let dropped = try #require(Clarifier.drop([items[2]], at: 0, in: rows, of: [rows]))
        #expect(dropped.name == "Move" && !dropped.madeSubItems)
        #expect(titles(items) == ["C", "A", "B"])
        Clarifier.undo(dropped.undo, in: context)
        #expect(titles(items) == ["A", "B", "C"])
    }

    @Test func aSubtaskDroppedAmongTheTopRowsIsUndoneAsMoveOutOfTask() throws {
        let items = items(["A", "B", "C"])
        items[1].parent = items[0]
        let rows = ListRow.rows(items, subtasks: .nested)
        let dropped = try #require(Clarifier.drop([items[1]], at: 3, in: rows, of: [rows]))
        #expect(dropped.name == "Move Out of Task")
        #expect(items[1].parent == nil)
    }

    @Test func aDropIntoAnotherGroupMovesThemIntoIt() throws {
        let calls = Context(name: "Calls")
        let home = Context(name: "Home")
        context.insert(calls)
        context.insert(home)
        let items = items(["A", "B"])
        items[0].contexts = [calls]
        items[1].contexts = [home]
        let callsGroup = DropGroup(id: "calls", headings: [.context(calls)])
        let homeGroup = DropGroup(id: "home", headings: [.context(home)])
        let rows = [ListRow(item: items[1])]
        let dropped = try #require(Clarifier.drop([items[0]], at: 0, in: rows, of: [rows], into: homeGroup, from: callsGroup))
        #expect(dropped.name == "Move")
        #expect((items[0].contexts ?? []).map(\.name) == ["Home"])
        #expect(Clarifier.drop([items[1]], at: 0, in: rows, of: [rows], into: DropGroup(id: "day", headings: []), from: homeGroup) == nil)
    }

    @Test func aDropThatChangesNothingIsNothing() {
        let items = items(["A", "B"])
        let rows = items.map { ListRow(item: $0) }
        #expect(Clarifier.drop([items[0]], at: 0, in: rows, of: [rows]) == nil)
        #expect(Clarifier.drop([items[0]], at: 0, in: [], of: []) == nil)
        #expect(Clarifier.drop([], at: 0, in: rows, of: [rows]) == nil)
    }

    @Test func aDropOntoARowPutsThemUnderIt() throws {
        let items = items(["Task", "A", "B"])
        let dropped = try #require(Clarifier.drop([items[1]], onto: items[0]))
        #expect(dropped.name == "Make Sub-item" && dropped.madeSubItems && dropped.items.map(\.title) == ["A"])
        let both = try #require(Clarifier.drop([items[2]], onto: items[0], before: items[1]))
        #expect(both.name == "Make Sub-item")
        let again = try #require(Clarifier.drop([items[1]], onto: items[0], before: items[2]))
        #expect(again.name == "Move" && !again.madeSubItems)
        #expect(Clarifier.drop([items[0]], onto: items[0]) == nil)
    }
}
