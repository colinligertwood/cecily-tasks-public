import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct TileDetailsTests {
    let today = OverviewTests.today

    func value(_ item: Item, in column: OverviewColumn?) -> RowValue {
        RowValue(ItemDetails(item: item, today: today), showsHidden: false, narrowedToArea: false, tile: column)
    }

    func context(_ name: String, in context: ModelContext) throws -> Context {
        try #require(try context.fetch(FetchDescriptor<Context>()).first { $0.name == name })
    }

    @Test func aWaitingTileShowsItsDetailsInARowsOrderAndPutsItsTaskOnALine() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let kitchen = context.insertItem("Kitchen refit", .action)
        let quote = context.insertItem("Quote from the plumber", .action, under: kitchen)
        quote.dueDate = today.adding(days: 3).storedDate
        quote.followUpDate = today.adding(days: 1).storedDate
        quote.waitingOn = "Dave"
        let row = value(quote, in: .waiting)
        #expect(row.details.map(\.field) == [.due, .followUp, .waitingFor])
        #expect(row.task == "Kitchen refit")
        #expect(value(quote, in: nil).details.map(\.field).first == .due && value(quote, in: nil).task == nil, "a list's row is as it was")
    }

    @Test func aListRowsDetailsRunWhenWhoWhatItTakesThenWhereItBelongs() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let kitchen = context.insertItem("Kitchen refit", .action)
        let call = context.insertItem("Call the plumber", .action, under: kitchen)
        call.dueDate = today.adding(days: -2).storedDate
        call.scheduledDate = today.adding(days: 1).storedDate
        call.contexts = [try self.context("Calls", in: context)]
        call.promisedTo = ["Sam"]
        #expect(value(call, in: nil).details.map(\.field) == [.due, .scheduled, .promisedTo, .contexts, .project])
    }

    @Test func todaysTilesLeaveOutAScheduledDayOfTodayButNotOneThatsPassed() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let call = context.insertItem("Call the bank", .action)
        call.scheduledDate = today.storedDate
        call.dueDate = today.adding(days: 2).storedDate
        #expect(value(call, in: .today).details.map(\.field) == [.due])
        call.scheduledDate = today.adding(days: -2).storedDate
        #expect(value(call, in: .today).details.map(\.field) == [.due, .scheduled])
        #expect(value(call, in: .actions).details.map(\.field) == [.due, .scheduled], "only Today leaves today out")
    }

    @Test func everyColumnShowsDetailsInARowsOrder() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let gift = context.insertItem("Gift for the neighbours", .inbox)
        gift.promisedTo = ["Sam"]
        gift.energy = .low
        let home = Area(name: "Home")
        context.insert(home)
        gift.area = home
        #expect(value(gift, in: nil).details.map(\.field) == [.promisedTo, .energy, .area])
        #expect(value(gift, in: .inbox).details.map(\.field) == [.promisedTo, .energy, .area])
        #expect(value(gift, in: .waiting).details.map(\.field) == [.promisedTo, .energy, .area])
    }

    @Test func timeAndContextsAreCompactOnATile() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let ring = context.insertItem("Ring the vet", .action)
        ring.contexts = [try self.context("Errands", in: context), try self.context("Calls", in: context)]
        ring.timeEstimate = .fifteenMinutes
        ring.energy = .low
        ring.dueDate = today.adding(days: 5).storedDate
        let row = value(ring, in: .actions)
        #expect(row.details.map(\.field) == [.due, .contexts, .timeEstimate, .energy])
        let tags = Dictionary(row.details.map { ($0.field, $0.tags) }, uniquingKeysWith: { first, _ in first })
        #expect(tags[.contexts]?.map(\.symbol) == ["phone", "bag"] && tags[.contexts]?.map(\.text) == ["Calls", "Errands"])
        #expect(tags[.timeEstimate]?.map(\.text) == ["15m"])
        #expect(tags[.energy]?.map(\.symbol) == ["bolt"] && tags[.energy]?.map(\.text) == ["Low"])
        #expect(tags[.energy]?.first?.help == "Low energy")
    }

    @Test func aTileCountsItsAttachmentsWhereAListShowsTheirSymbol() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let claim = context.insertItem("Insurance claim", .action)
        #expect(value(claim, in: .actions).marks.isEmpty)
        for name in ["receipt.pdf", "photo.jpg"] {
            let attachment = TasksCore.Attachment(filename: name, contentType: "com.adobe.pdf", data: Data([1, 2, 3]))
            context.insert(attachment)
            attachment.item = claim
        }
        try context.save()
        let mark = try #require(value(claim, in: .actions).marks.first)
        #expect(mark.symbol == "paperclip" && mark.text == "2" && mark.help == "2 attachments" && mark.spoken == "2 attachments")
        #expect(value(claim, in: nil).marks.map(\.text) == ["2 attachments"])
    }
}
