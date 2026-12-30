import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// The choices offered for an item's details, and moving items between lists, as both apps do.
@MainActor
struct DetailOptionsTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory(seeded: true)
    }

    @Test func anAreaIsChosenFromNoneAndTheAreasInTheirOrder() throws {
        _ = context.insertArea("Work", order: 1)
        let home = context.insertArea("Home", order: 0)
        let item = context.insertItem("Boiler", .action, area: home)
        let options = try #require(DetailOptions.options(for: .area, of: [item], in: context))
        #expect(options.map(\.name) == ["None", "Home", "Work"] && options.map(\.isOn) == [false, true, false])
        options[0].change(item)
        #expect(item.area == nil)
    }

    @Test func whoItsWaitingForIsChosenFromThePeopleAlreadyNamed() throws {
        let quote = context.insertItem("Quote", .action)
        quote.waitingOn = "Sam"
        let keys = context.insertItem("Keys", .action)
        let options = try #require(DetailOptions.options(for: .waitingFor, of: [keys], in: context))
        #expect(options.map(\.name) == ["None", "Sam"])
        options[1].change(keys)
        #expect(keys.waitingOn == "Sam" && keys.list == .waiting)
        #expect(DetailOptions.options(for: .due, of: [keys], in: context) == nil, "a day isn't chosen from a list")
    }

    @Test func movingToActionsActivatesSomedayAndTakesBackWaiting() throws {
        let idea = context.insertItem("Learn Welsh", .someday)
        let quote = context.insertItem("Quote", .action)
        quote.waitingOn = "Sam"
        let note = context.insertItem("Manual", .reference)
        let undos = Clarifier.move([idea, quote, note], to: .action, today: LocalDate(2026, 11, 8))
        #expect(idea.list == .action && quote.list == .action && quote.waitingOn == nil && note.list == .action)
        #expect(undos.count == 3)
        for undo in undos.reversed() { Clarifier.undo(undo, in: context) }
        #expect(idea.list == .someday && quote.waitingOn == "Sam" && note.list == .reference)
    }

    @Test func movingASomedayTaskTakesItsSubtasks() throws {
        let task = context.insertItem("Paint the shed", .action)
        let step = context.insertItem("Buy paint", .action, under: task)
        _ = Clarifier.move([task], to: .someday, today: LocalDate(2026, 11, 8))
        #expect(task.list == .someday && step.parent === task)
        #expect(Clarifier.move([task], to: .someday, today: LocalDate(2026, 11, 8)).isEmpty, "already there")
    }
}

/// What can wait for someone.
@MainActor
struct CanWaitTests {
    @Test func anythingCanWaitButSomethingTrashed() throws {
        let context = try ModelContext.inMemory()
        let action = context.insertItem("Quote", .action)
        let note = context.insertItem("Boiler manual", .reference)
        let plain = context.insertItem("Receipt", .reference)
        _ = context.insertItem("Page 2", .reference, under: note)
        let trashed = context.insertItem("Old", .action)
        trashed.trashedAt = .now
        #expect(action.canWait && plain.canWait && note.canWait && !trashed.canWait)
    }
}
