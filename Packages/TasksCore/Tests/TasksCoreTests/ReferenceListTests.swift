import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct ReferenceListTests {
    static let today = LocalDate(2026, 10, 21)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func project(_ title: String, area: Area? = nil, order: Double = 0) -> Item {
        context.insertItem(title, .action, area: area, order: order)
    }

    func note(_ title: String, area: Area? = nil, project: Item? = nil) -> Item {
        context.insertItem(title, .reference, area: area, under: project)
    }

    func names(_ groups: [ReferenceGroup]) -> [String] {
        groups.map { "\($0.area?.name ?? "-")/\($0.project?.title ?? "-")" }
    }

    @Test func groupedByAreaThenProjectWithNoProjectFirstAndNoAreaLast() {
        let home = context.insertArea("Home", order: 1)
        let family = context.insertArea("Family", order: 0)
        let kitchen = project("Kitchen", area: home, order: 1)
        let shed = project("Shed", area: home, order: 0)
        let errands = project("Errands")
        let items = [
            note("Worktop", project: kitchen), note("Manual"), note("Router", area: home), note("Packing", area: family),
            note("Tip opening hours", project: shed), note("Shopping", project: errands), note("Tool list", project: shed),
        ]
        let groups = ReferenceList.groups(items, today: Self.today, doneSince: nil)
        #expect(names(groups) == ["Family/-", "Home/-", "Home/Shed", "Home/Kitchen", "-/-", "-/Errands"])
        #expect(
            groups.map { Set($0.items.map(\.title)) } == [
                ["Packing"], ["Router"], ["Tip opening hours", "Tool list"], ["Worktop"], ["Manual"], ["Shopping"],
            ])
    }

    @Test func aNoteUnderAnotherNoteShowsUnderItAndNotInAGroupOfItsOwn() {
        let manual = note("Boiler manual")
        let page = note("Wiring diagram", project: manual)
        let task = project("Service the boiler")
        let receipt = note("Last service", project: task)
        let groups = ReferenceList.groups([manual, page, task, receipt], today: Self.today, doneSince: nil)
        #expect(names(groups) == ["-/-", "-/Service the boiler"])
        #expect(groups.map { $0.items.map(\.title) } == [["Boiler manual"], ["Last service"]])
        let rows = ListRow.rows(groups[1].items, subtasks: SubtaskRows(nests: true, standsAlone: true, today: Self.today, doneSince: .distantPast))
        #expect(rows.map(\.item.title) == ["Last service"])
    }

    @Test func onlyReferenceItemsShowingTodayWithThoseMarkedDone() {
        let filed = note("Router")
        let action = note("Call Sam")
        action.bucket = .action
        let trashed = note("Trashed")
        trashed.trashedAt = .now
        let someday = note("Someday")
        someday.bucket = .someday
        let sub = note("Subtask", project: action)
        let dayStart = Date(timeIntervalSince1970: 2_000_000)
        let doneBefore = note("Done before")
        doneBefore.markDone(at: dayStart.addingTimeInterval(-60))
        let shown = ReferenceList.groups([filed, action, trashed, someday, sub, doneBefore], today: Self.today, doneSince: dayStart)
        #expect(Set(shown.flatMap(\.items).map(\.title)) == ["Router", "Subtask", "Done before"], "a note isn't done, so one marked done stays")
    }
}

/// What Someday and Reference share: their items grouped by area, in the list's order.
@MainActor
struct AreaGroupsTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    /// Each of `list`'s groups, as its area's name and its items' titles.
    func groups(_ items: [Item], in list: Bucket) -> [(area: String?, titles: [String])] {
        let today = LocalDate(2026, 10, 21)
        return list == .someday
            ? SomedayList.groups(items, today: today, doneSince: nil).map { ($0.area?.name, $0.items.map(\.title)) }
            : ReferenceList.groups(items, today: today, doneSince: nil).map { ($0.area?.name, $0.items.map(\.title)) }
    }

    @Test(arguments: [Bucket.someday, .reference])
    func eachGroupIsInTheListsOrder(list: Bucket) {
        let items = [context.insertItem("Moved down", list, order: 1), context.insertItem("Older", list), context.insertItem("Newer", list)]
        items[2].createdAt = items[1].createdAt.addingTimeInterval(60)
        let last = context.insertItem("Moved further", list, order: 2)
        #expect(groups(items + [last], in: list).first?.titles == ["Newer", "Older", "Moved down", "Moved further"])
    }

    @Test(arguments: [Bucket.someday, .reference])
    func anItemIsInItsOwnAreaOrElseItsProjects(list: Bucket) {
        let home = context.insertArea("Home", order: 0)
        let family = context.insertArea("Family", order: 1)
        let kitchen = context.insertItem("Kitchen", .action, area: home)
        let fridge = context.insertItem("Wine fridge", list, under: kitchen)
        let recipes = context.insertItem("Recipes", list, area: family, under: kitchen)
        #expect(groups([fridge, recipes], in: list).map(\.area) == ["Home", "Family"])
    }
}
