import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct RequiredDetailsTests {
    static let today = LocalDate(2026, 10, 20)
    let context: ModelContext
    let home: Area
    let calls: Context

    init() throws {
        context = try .inMemory(seeded: true)
        home = Area(name: "Home")
        context.insert(home)
        calls = try #require(try context.fetch(FetchDescriptor<Context>()).first { $0.name == "Calls" })
        try context.save()
    }

    private var settings: AppSettings {
        get throws { try #require(try context.fetch(FetchDescriptor<AppSettings>()).first) }
    }

    /// Requires `required` and gives `defaults`, in the settings record.
    private func set(_ required: Set<ItemField>, defaults: DetailValues = DetailValues()) throws {
        RequiredDetails(required: required, defaults: defaults).write(to: try settings)
        try context.save()
    }

    @Test func theSettingsRecordKeepsWhatsRequiredAndEachDefault() throws {
        let record = try settings
        let before = record.modifiedAt
        let details = RequiredDetails(
            required: [.energy, .area],
            defaults: DetailValues(area: home.id, promisedTo: ["Sam"], contexts: [calls.id], timeEstimate: .fifteenMinutes))
        details.write(to: record, at: before.addingTimeInterval(60))
        #expect(record.requiredRaw == ["area", "energy"])
        #expect(record.modifiedAt == before.addingTimeInterval(60))
        #expect(RequiredDetails.current(in: context) == details)
        details.write(to: record, at: before.addingTimeInterval(120))
        #expect(record.modifiedAt == before.addingTimeInterval(60))
        RequiredDetails().write(to: record)
        #expect(record.requiredRaw.isEmpty && record.defaultsJSON == nil)
        #expect(RequiredDetails.current(in: context) == RequiredDetails())
    }

    @Test(arguments: [
        (Bucket.inbox, [ItemField]()), (.action, [.area, .promisedTo, .energy]), (.waiting, [.area, .promisedTo, .energy]),
        (.someday, [.area, .promisedTo, .energy]), (.reference, [.area]), (.trash, []),
    ])
    func eachListRequiresItsOwnDetails(bucket: Bucket, fields: [ItemField]) {
        let details = RequiredDetails(required: [.energy, .promisedTo, .area])
        #expect(details.fields(in: bucket) == fields)
    }

    @Test func onlyItemsMovingInThatLackADetailAreAsked() throws {
        let details = RequiredDetails(required: [.area, .energy])
        let bare = Item(title: "Call the plumber", bucket: .inbox)
        let withArea = Item(title: "Fix the gate", bucket: .inbox)
        let there = Item(title: "Already filed", bucket: .action)
        [bare, withArea, there].forEach(context.insert)
        withArea.area = home
        #expect(details.missing(of: bare, in: .action) == [.area, .energy])
        #expect(details.lacking([bare, withArea, there], into: .action).map(\.title) == ["Call the plumber", "Fix the gate"])
        #expect(details.missing(of: [withArea, there], into: .action) == [.energy])
        #expect(details.missing(of: [withArea], into: .reference).isEmpty)
        #expect(details.missing(of: [bare], into: .inbox).isEmpty)
    }

    @Test func fillingInGivesOnlyWhatsLackingAndHasADefault() throws {
        let gone = UUID()
        let details = RequiredDetails(
            required: [.area, .contexts, .timeEstimate, .energy], defaults: DetailValues(area: gone, contexts: [calls.id], energy: .low))
        let item = Item(title: "Book the boiler service", bucket: .inbox)
        context.insert(item)
        item.timeEstimate = .thirtyMinutes
        details.fillDefaults([item], into: .someday)
        #expect(item.area == nil && item.contexts?.map(\.name) == ["Calls"] && item.timeEstimate == .thirtyMinutes && item.energy == .low)
        #expect(details.missing(of: item, in: .someday) == [.area])
    }

    @Test func aCapturedLineTakesTheDefaultsItDoesntName() throws {
        let errands = try #require(try context.fetch(FetchDescriptor<Context>()).first { $0.name == "Errands" })
        let office = Area(name: "Office")
        context.insert(office)
        try set([], defaults: DetailValues(area: home.id, promisedTo: ["Sam"], contexts: [calls.id], energy: .high))
        let items = Capture.add("Pick up the parcel @errands\nPlain one", source: .quickAdd, today: Self.today, in: context)
        #expect(items.map { $0.contexts?.map(\.name) ?? [] } == [["Errands"], ["Calls"]])
        #expect(items.allSatisfy { $0.area === home && $0.promisedTo == ["Sam"] && $0.energy == .high })
        let narrowed = Capture.add("In the office", source: .quickAdd, today: Self.today, area: office.id, in: context)
        #expect(narrowed.first?.area === office)
        _ = errands
    }

    @Test func anEntryKeepsWhatsChosenEvenNoneAndDefaultsTheRest() throws {
        try set([.area], defaults: DetailValues(area: home.id, promisedTo: ["Sam"], timeEstimate: .fiveMinutes))
        var details = CaptureDetails()
        details.timeEstimate = .chosen(nil)
        let item = try #require(
            Capture.add(entry: "Order filters", details: details, source: .quickAdd, today: Self.today, in: context))
        #expect(item.area === home && item.promisedTo == ["Sam"] && item.timeEstimate == nil)
        details.bucket = .chosen(.reference)
        let note = try #require(Capture.add(entry: "Filter sizes", details: details, source: .quickAdd, today: Self.today, in: context))
        #expect(note.area === home && note.promisedTo.isEmpty)
    }

    @Test func anEntryInTheNarrowedAreaKeepsIt() throws {
        let office = Area(name: "Office")
        context.insert(office)
        try set([], defaults: DetailValues(area: home.id))
        let item = try #require(
            Capture.add(entry: "Print the forms", details: CaptureDetails(), area: office.id, source: .quickAdd, today: Self.today, in: context))
        #expect(item.area === office)
    }

    @Test func theChoicesTickWhatsChosenAndToggleSeveral() throws {
        var values = DetailValues(promisedTo: ["Priya"])
        let area = values.options(for: .area, in: context)
        #expect(area.map(\.name) == ["None", "Home"] && area.map(\.isOn) == [true, false])
        area[1].change(&values)
        #expect(values.area == home.id && values.describe(.area, in: context) == "Home")
        let people = values.options(for: .promisedTo, in: context)
        #expect(people.map(\.name) == ["Priya"] && people[0].isOn)
        people[0].change(&values)
        #expect(values.promisedTo.isEmpty && values.describe(.promisedTo, in: context) == nil)
        let contexts = values.options(for: .contexts, in: context)
        contexts.first { $0.name == "Calls" }?.change(&values)
        #expect(values.contexts == [calls.id] && values.describe(.contexts, in: context) == "Calls")
    }
}

extension RequiredDetailsTests {
    @Test func aSharedItemAndANewBlankItemTakeTheDefaults() throws {
        try set([], defaults: DetailValues(area: home.id, energy: .low))
        let shared = SharedItem(title: "Article", text: "", link: nil, file: nil).add(to: context)
        let blank = NewRecord.item(in: .inbox, in: context)
        #expect(shared.area === home && shared.energy == .low)
        #expect(blank.area === home && blank.energy == .low)
    }
}
