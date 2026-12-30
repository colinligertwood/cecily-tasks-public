import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct SomedayListTests {
    static let today = LocalDate(2026, 10, 21)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    func project(_ title: String, _ bucket: Bucket = .someday, area: Area? = nil) -> Item {
        let project = item(title, area: area)
        if bucket == .trash { project.trashedAt = .now } else { project.bucket = bucket }
        return project
    }

    func item(_ title: String, area: Area? = nil, project: Item? = nil) -> Item {
        context.insertItem(title, .someday, area: area, under: project)
    }

    func groups(_ items: [Item]) -> [SomedayGroup] {
        SomedayList.groups(items, today: Self.today, doneSince: nil)
    }

    @Test func groupedByAreaInTheAreasOrderWithNoAreaLast() {
        let home = context.insertArea("Home", order: 1)
        let family = context.insertArea("Family", order: 0)
        let items = [project("Sourdough", area: home), project("Allotment"), item("Pottery"), item("Lisbon", area: family), item("Sail", area: home)]
        let groups = groups(items)
        #expect(groups.map(\.area?.name) == ["Family", "Home", nil])
        #expect(groups.map { Set($0.items.map(\.title)) } == [["Lisbon"], ["Sourdough", "Sail"], ["Allotment", "Pottery"]])
    }

    @Test func onlySomedayItemsShowingToday() {
        let open = item("Sail")
        let action = item("Action")
        action.bucket = .action
        let activeProject = project("Active project", .action)
        #expect(groups([open, action, activeProject]).flatMap(\.items).map(\.title) == ["Sail"])
    }

    @Test(arguments: [
        (ItemStatus.open, Bucket.action, true), (.open, .someday, false), (.done, .action, false), (.dropped, .action, false), (.open, .trash, false),
    ])
    func itemsUnderATaskShowWhileItsActive(status: ItemStatus, bucket: Bucket, shown: Bool) {
        let kitchen = project("Kitchen", bucket)
        kitchen.status = status
        let item = item("Wine fridge", project: kitchen)
        #expect(groups([item]).flatMap(\.items).isEmpty == !shown)
    }

    @Test func activateMovesItemsToActionsAndMakesProjectsActive() throws {
        let kitchen = project("Kitchen", .action)
        let moving = item("Wine fridge", project: kitchen)
        let sourdough = project("Sourdough")
        try context.save()
        let undo = try #require(Clarifier.activate([moving, sourdough]))
        #expect(moving.bucket == .action && moving.project === kitchen && moving.isInActions(today: Self.today))
        #expect(sourdough.isActive)
        Clarifier.undo(undo, in: context)
        #expect(moving.bucket == .someday && sourdough.bucket == .someday && moving.project === kitchen)
        moving.bucket = .reference
        #expect(Clarifier.activate([moving]) == nil)
    }

    @Test func activatingAnItemActivatesItsSomedayProject() throws {
        let sourdough = project("Sourdough")
        let basket = item("Buy a proving basket", project: sourdough)
        let flour = item("Find rye flour", project: sourdough)
        try context.save()
        let undo = try #require(Clarifier.activate([basket, flour]))
        #expect(sourdough.isActive && basket.isInActions(today: Self.today) && flour.isInActions(today: Self.today))
        Clarifier.undo(undo, in: context)
        #expect(sourdough.bucket == .someday && basket.bucket == .someday && flour.bucket == .someday)
    }
}
