import AppKit
import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// The Group By at the end of the filter bar on the Inbox, Tasks and Someday.
@MainActor
struct ListGroupingTests {
    let model: AppModel
    let home: Area

    init() throws {
        model = try Store.open().get().model
        home = Area(name: "Home")
        model.context.insert(home)
        model.save()
    }

    func item(_ title: String, _ bucket: Bucket, in area: Area? = nil) -> Item {
        let item = Item(title: title, bucket: bucket)
        model.context.insert(item)
        item.area = area
        model.save()
        return item
    }

    @Test func eachListOffersTasksGroupingsAndTheInboxItsDaysFirst() {
        let names = ActionsGrouping.allCases.map(\.name)
        #expect(ListChoices.groupings(of: .actions, model).map(\.name) == names)
        #expect(ListChoices.groupings(of: .someday, model).map(\.name) == names)
        #expect(ListChoices.groupings(of: .inbox, model).map(\.name) == ["By Day Added"] + names)
        #expect(model.inboxGrouping == nil && model.somedayGrouping == .area && model.actionsGrouping == .context)
    }

    @Test func choosingAGroupingGroupsOnlyThatList() throws {
        let choice = try #require(ListChoices.groupings(of: .inbox, model).first { $0.name == ActionsGrouping.area.name })
        choice.choose()
        #expect(model.inboxGrouping == .area && model.actionsGrouping == .context && model.somedayGrouping == .area)
        #expect(ListChoices.groupings(of: .inbox, model).first { $0.isChosen() }?.name == ActionsGrouping.area.name)
    }

    @Test func theInboxGroupedByAreaHasAPartForEachAndOneForNone() {
        let tidy = item("Tidy the shed", .inbox, in: home)
        let call = item("Call the bank", .inbox)
        model.inboxGrouping = .area
        let rows = InboxRows([tidy, call], model: model)
        #expect(rows.parts.map { $0.1.map(\.item.title) } == [["Tidy the shed"], ["Call the bank"]])
        #expect(rows.parts.map { $0.0.header?.lines.first?.name } == ["Home", Area.noneName])
        model.inboxGrouping = nil
        let byDay = InboxRows([tidy, call], model: model)
        #expect(byDay.parts.count == 1 && byDay.parts[0].1.count == 2)
    }

    @Test func theViewMenuHasNoGroupingAreaOrFilters() throws {
        let commands = MenuCommands()
        let bar = MainMenu.make(model: model, commands: commands)
        let view = try #require(bar.item(withTitle: "View")?.submenu)
        for title in ["Group and Filter", "Filter Lists", "Area"] { #expect(view.item(withTitle: title) == nil, "\(title)") }
        #expect(!view.items.contains { ActionsGrouping.allCases.map(\.name).contains($0.title) })
    }
}
