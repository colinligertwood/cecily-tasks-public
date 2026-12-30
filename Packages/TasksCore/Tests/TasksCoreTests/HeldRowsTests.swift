import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Rows held where they were shown after a change, and rows just put under a task, shown nested
/// under it.
@MainActor
struct HeldRowsTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func item(_ title: String, under parent: Item? = nil) -> Item {
        let item = Item(title: title, list: .action)
        context.insert(item)
        item.parent = parent
        return item
    }

    /// Each part's rows as an outline: each title after a dash for each level it's nested.
    func outline(_ sections: [[ListRow]]) -> [[String]] {
        sections.map { $0.map { String(repeating: "-", count: $0.depth) + $0.item.title } }
    }

    /// Each part's name, then its rows as an outline.
    func outline(_ parts: [(String, [ListRow])]) -> [String] {
        parts.map { name, rows in ([name + ":"] + outline([rows])[0]).joined(separator: " ") }
    }

    /// `parts` once `held` is held where it shows in `shown`.
    func holding(_ held: [Item], shown: [(String, [ListRow])], now parts: [(String, [ListRow])]) -> [(String, [ListRow])] {
        let places = ListRow.places(of: Set(held.map(\.id)), in: shown) { $0 }
        return ListRow.holding(parts, at: places) { $0 }
    }

    @Test func aChangedRowHoldsItsPlace() {
        let (a, b, c) = (item("A"), item("B"), item("C"))
        let shown = [("Calls", [ListRow(item: a), ListRow(item: b), ListRow(item: c)])]
        let now = [("Calls", [ListRow(item: a), ListRow(item: c)]), ("Errands", [ListRow(item: b)])]
        #expect(outline(holding([b], shown: shown, now: now)) == ["Calls: A B C", "Errands:"])
    }

    @Test func aRowThatLeftTheListStaysInIt() {
        let (a, b) = (item("A"), item("B"))
        let shown = [("Due", [ListRow(item: a), ListRow(item: b)])]
        #expect(outline(holding([b], shown: shown, now: [("Due", [ListRow(item: a)])])) == ["Due: A B"])
    }

    @Test func aPartThatsGoneComesBackWhereItWas() {
        let (a, b) = (item("A"), item("B"))
        let shown = [("Calls", [ListRow(item: a)]), ("Errands", [ListRow(item: b)])]
        let now = [("Errands", [ListRow(item: b), ListRow(item: a)])]
        #expect(outline(holding([a], shown: shown, now: now)) == ["Calls: A", "Errands: B"])
    }

    @Test func aRowInSeveralPartsHoldsEachPlace() {
        let (a, b) = (item("A"), item("B"))
        let shown = [("Calls", [ListRow(item: a)]), ("Errands", [ListRow(item: a), ListRow(item: b)])]
        let now = [("Errands", [ListRow(item: b)]), ("Home", [ListRow(item: a)])]
        #expect(outline(holding([a], shown: shown, now: now)) == ["Calls: A", "Errands: A B", "Home:"])
    }

    @Test func whatsUnderItNowComesWithItAtItsDepth() {
        let task = item("Paint the shed")
        let held = item("Buy brushes", under: task)
        let step = item("Measure", under: held)
        let added = item("Choose a colour", under: held)
        let shown = [
            ("Calls", [ListRow(item: task), ListRow(item: held, depth: 1, under: task), ListRow(item: step, depth: 2, under: held)])
        ]
        let now = [
            ("Calls", [ListRow(item: task)]),
            ("Errands", [ListRow(item: held), ListRow(item: step, depth: 1, under: held), ListRow(item: added, depth: 1, under: held)]),
        ]
        let result = holding([held], shown: shown, now: now)
        #expect(outline(result) == ["Calls: Paint the shed -Buy brushes --Measure --Choose a colour", "Errands:"])
        #expect(result[0].1[1].under === task)
    }

    @Test func itFollowsTheRowItFollowedPastWhatsUnderThatRow() {
        let (a, b, c) = (item("A"), item("B"), item("C"))
        let step = item("Step", under: a)
        let shown = [("All", [ListRow(item: a), ListRow(item: b), ListRow(item: c)])]
        let now = [("All", [ListRow(item: c), ListRow(item: a), ListRow(item: step, depth: 1, under: a)])]
        #expect(outline(holding([b], shown: shown, now: now)) == ["All: C A -Step B"])
    }

    @Test func aRowInAnotherPartIsNestedUnderTheTask() {
        let task = item("Paint the shed")
        let moved = item("Buy brushes", under: task)
        let step = item("Measure", under: moved)
        let other = item("Call Sam")
        let sections = [
            [ListRow(item: task), ListRow(item: other)],
            [ListRow(item: moved, under: nil), ListRow(item: step, depth: 1, under: moved)],
        ]
        let nested = ListRow.nesting(sections, under: task.id, moved: [moved.id])
        #expect(outline(nested) == [["Paint the shed", "-Buy brushes", "--Measure", "Call Sam"], []])
        #expect(nested[0][1].under === task)
    }

    @Test func aRowShownInSeveralPartsIsNestedOnce() {
        let task = item("Paint the shed")
        let moved = item("Buy brushes", under: task)
        let sections = [[ListRow(item: moved)], [ListRow(item: task)], [ListRow(item: moved)]]
        #expect(outline(ListRow.nesting(sections, under: task.id, moved: [moved.id])) == [[], ["Paint the shed", "-Buy brushes"], []])
    }

    @Test func aRowAlreadyUnderTheTaskStays() {
        let task = item("Paint the shed")
        let first = item("Sand", under: task)
        let moved = item("Buy brushes", under: task)
        let sections = [[ListRow(item: task), ListRow(item: first, depth: 1, under: task), ListRow(item: moved, depth: 1, under: task)]]
        #expect(ListRow.nesting(sections, under: task.id, moved: [moved.id]) == sections)
    }

    @Test func aRowAlreadyUnderTheTaskInItsPartIsntNestedAgain() {
        let task = item("Paint the shed")
        let moved = item("Buy brushes", under: task)
        let sections = [[ListRow(item: moved)], [ListRow(item: task), ListRow(item: moved, depth: 1, under: task)]]
        #expect(outline(ListRow.nesting(sections, under: task.id, moved: [moved.id])) == [[], ["Paint the shed", "-Buy brushes"]])
    }

    @Test func nothingMovesWithoutTheTasksRowOrOnceUndone() {
        let task = item("Paint the shed")
        let moved = item("Buy brushes", under: task)
        let loose = item("Call Sam")
        let sections = [[ListRow(item: moved)], [ListRow(item: loose)]]
        #expect(ListRow.nesting(sections, under: task.id, moved: [moved.id]) == sections)
        let withTask = [[ListRow(item: task)], [ListRow(item: loose)]]
        #expect(ListRow.nesting(withTask, under: task.id, moved: [loose.id]) == withTask, "not under the task")
    }
}
