import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct CopyTests {
    nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    nonisolated static let fence = """
        ## Paint the fence

        - [ ] Sand it
        - [ ] First coat
          - [ ] Buy brushes

        Green paint.
        """
    nonisolated static let plumber = """
        ## Call the plumber

        - Done: 2026-10-21
        """
    nonisolated static let coat = """
        ## First coat

        - [ ] Buy brushes
        """

    nonisolated static let cases: [([String], String)] = [
        (["Call the plumber", "Paint the fence"], [plumber, fence].joined(separator: "\n\n")),
        (["Paint the fence", "Call the plumber"], [fence, plumber].joined(separator: "\n\n")),
        (["Paint the fence", "Buy brushes"], fence),
        (["Buy brushes", "Paint the fence"], fence),
        (["First coat", "Buy brushes"], coat),
        (["Buy brushes"], "## Buy brushes"),
        (["Loop one", "Loop two"], "## Loop one\n\n- [ ] Loop two"),
        (["Loop two", "Loop one"], "## Loop two\n\n- [ ] Loop one"),
        (["Loop one"], "## Loop one\n\n- [ ] Loop two"),
        (["Thrown out", "Paint the fence"], "## Thrown out\n\n" + fence),
    ]

    let context: ModelContext
    var items: [String: Item] = [:]

    /// A task with notes, two subtasks and one under those, a finished action, two items that are
    /// each other's subtasks, and a subtask in the Trash.
    init() throws {
        context = try .inMemory()
        func add(_ title: String, under parent: String? = nil) {
            let item = Item(title: title, list: .action)
            item.sortOrder = Double(items.count)
            context.insert(item)
            item.parent = parent.flatMap { items[$0] }
            items[title] = item
        }
        add("Paint the fence")
        add("Sand it", under: "Paint the fence")
        add("First coat", under: "Paint the fence")
        add("Buy brushes", under: "First coat")
        add("Thrown out", under: "Paint the fence")
        add("Call the plumber")
        add("Loop one")
        add("Loop two", under: "Loop one")
        items["Paint the fence"]?.body = "Green paint.\n"
        items["Call the plumber"]?.markDone(at: LocalDate(2026, 10, 21).date(in: Self.calendar, hour: 10, minute: 30))
        items["Thrown out"]?.trashedAt = .now
        items["Loop one"]?.parent = items["Loop two"]
        try context.save()
    }

    @Test(arguments: cases)
    func copying(_ titles: [String], _ expected: String) {
        let chosen = titles.compactMap { items[$0] }
        #expect(MarkdownExport.markdown(copying: chosen, from: "Tasks", calendar: Self.calendar) == "# Tasks\n\n" + expected + "\n")
    }
}
