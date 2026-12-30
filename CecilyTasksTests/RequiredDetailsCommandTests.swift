import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Moves into a list whose required details an item lacks: asked for first, made once they're
/// chosen, and undone in one step.
@MainActor
struct RequiredDetailsCommandTests {
    let model: AppModel
    let home: Area

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
        model.undoManager?.groupsByEvent = false
        home = Area(name: "Home")
        model.context.insert(home)
        let settings = try #require(try model.context.fetch(FetchDescriptor<AppSettings>()).first)
        RequiredDetails(required: [.area], defaults: DetailValues(area: home.id)).write(to: settings)
        model.save()
    }

    func item(_ title: String, _ list: Bucket) -> Item {
        let item = Item(title: title, bucket: list)
        model.context.insert(item)
        model.save()
        return item
    }

    @Test func aMoveWaitsForWhatsMissingThenTakesItAndUndoesAsOne() throws {
        let item = item("Call the plumber", .inbox)
        model.undoManager?.beginUndoGrouping()
        model.perform(.move(.someday), [item])
        let ask = try #require(model.askingRequired)
        #expect(item.list == .inbox && ask.fields == [.area] && ask.bucket == .someday)
        model.fill(ask, with: DetailValues(area: home.id), waitingFor: nil)
        model.undoManager?.endUndoGrouping()
        #expect(model.askingRequired == nil && item.list == .someday && item.area === home)
        model.undoManager?.undo()
        #expect(item.list == .inbox && item.area == nil)
    }

    @Test func anItemWithTheDetailsMovesAtOnce() {
        let item = item("Fix the gate", .inbox)
        item.area = home
        model.save()
        model.perform(.move(.action), [item])
        #expect(model.askingRequired == nil && item.list == .action)
    }

    @Test func theInboxNeedsNothing() {
        let item = item("Water the plants", .action)
        model.perform(.move(.inbox), [item])
        #expect(model.askingRequired == nil && item.list == .inbox)
    }

    @Test func movingToWaitingAsksWhoWithTheDetails() throws {
        let item = item("Quote for the roof", .inbox)
        model.perform(.move(.waiting), [item])
        let ask = try #require(model.askingRequired)
        #expect(ask.asksWaitingFor && model.askingWaitingFor == nil)
        model.fill(ask, with: DetailValues(area: home.id), waitingFor: "Priya")
        #expect(item.list == .waiting && item.waitingFor == "Priya" && item.area === home && model.askingWaitingFor == nil)
    }

    @Test func quickEntryAddsToTheInboxAndAsksToMoveIt() throws {
        var details = CaptureDetails()
        details.bucket = .chosen(.action)
        details.area = .chosen(nil)
        #expect(model.add(entry: "Order the tiles", details: details))
        let item = try #require(try model.context.fetch(FetchDescriptor<Item>()).first { $0.title == "Order the tiles" })
        let ask = try #require(model.askingRequired)
        #expect(item.list == .inbox && ask.bucket == .action)
        model.fill(ask, with: DetailValues(area: home.id), waitingFor: nil)
        #expect(item.list == .action && item.area === home)
    }

    @Test func quickEntrysDefaultsMeanNothingsAsked() throws {
        var details = CaptureDetails()
        details.bucket = .chosen(.someday)
        #expect(model.add(entry: "Repaint the fence", details: details))
        let item = try #require(try model.context.fetch(FetchDescriptor<Item>()).first { $0.title == "Repaint the fence" })
        #expect(model.askingRequired == nil && item.list == .someday && item.area === home)
    }
}
