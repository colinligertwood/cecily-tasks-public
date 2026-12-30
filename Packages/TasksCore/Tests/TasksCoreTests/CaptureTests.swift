import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct CaptureTests {
    /// Tuesday.
    static let today = LocalDate(2026, 10, 20)
    let context: ModelContext

    init() throws {
        context = try .inMemory(seeded: true)
        context.insertProject("Kitchen refit", withSubtask: true)
        context.insertProject("Old move", withSubtask: true).status = .done
        try context.save()
    }

    /// Captures `text` from Quick Add today, an item for each line.
    func add(_ text: String, area: UUID? = nil, bucket: Bucket = .inbox, scheduled: LocalDate? = nil) -> [Item] {
        Capture.add(text, source: .quickAdd, today: Self.today, area: area, bucket: bucket, scheduled: scheduled, in: context)
    }

    /// Captures `text` from Quick Add today as one entry.
    func add(entry text: String, _ details: CaptureDetails = CaptureDetails(), defaults: CaptureDetails = CaptureDetails(), area: UUID? = nil)
        -> Item?
    {
        Capture.add(entry: text, details: details, defaults: defaults, area: area, source: .quickAdd, today: Self.today, in: context)
    }

    @Test func eachLineLandsInTheInboxWithWhatItNamed() throws {
        let items = add("Ask about worktops #kitchen-refit @calls due:fri\nWater plants every weekday\nPlain one")
        try context.save()
        #expect(items.map(\.title) == ["Ask about worktops", "Water plants", "Plain one"])
        #expect(items.allSatisfy { $0.bucket == .inbox && $0.status == .open && $0.source == .quickAdd })
        #expect(items[0].project?.title == "Kitchen refit" && items[0].contexts?.map(\.name) == ["Calls"])
        #expect(items[0].dueDate.map(LocalDate.init(day:)) == LocalDate(2026, 10, 23))
        #expect(items[1].repeatRule?.naturalText == "every weekday" && items[1].repeatRule?.rrule == "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")
        #expect(items[2].project == nil && items[2].contexts?.isEmpty == true)
    }

    @Test func anEntrysFirstLineIsItsTitleAndTheRestItsNotes() throws {
        let item = try #require(add(entry: "\nAsk about worktops @calls due:fri\n\n- Granite or oak?\n- **Budget** first\n\n"))
        #expect(item.title == "Ask about worktops" && item.bucket == .inbox)
        #expect(item.body == "- Granite or oak?\n- **Budget** first")
        #expect(item.contexts?.map(\.name) == ["Calls"] && item.dueDate.map(LocalDate.init(day:)) == LocalDate(2026, 10, 23))
    }

    @Test func aNoteFromAnEntryTakesOnlyANotesDetails() throws {
        let home = Area(name: "Home")
        context.insert(home)
        var details = CaptureDetails()
        details.bucket = .chosen(.reference)
        details.area = .chosen(home.id)
        details.timeEstimate = .chosen(.fifteenMinutes)
        details.repeats = .chosen("every 2 weeks")
        details.promisedTo = .chosen(["Sam"])
        let note = try #require(add(entry: "Boiler manual @calls due:fri", details))
        #expect(note.bucket == .reference && note.area === home)
        #expect(
            note.dueDate == nil && note.timeEstimate == nil && note.repeatRule == nil && note.promisedTo.isEmpty && note.contexts?.isEmpty == true)
    }

    @Test func anEntrysChosenDetailsWinOverItsTokens() throws {
        let home = Area(name: "Home")
        context.insert(home)
        let errands = try #require(try context.fetch(FetchDescriptor<Context>()).first { $0.name != "Calls" })
        var details = CaptureDetails()
        details.area = .chosen(home.id)
        details.due = .chosen(LocalDate(2026, 11, 2))
        details.contexts = .chosen([errands.id])
        details.repeats = .chosen("every 2 weeks")
        details.timeEstimate = .chosen(.fifteenMinutes)
        details.energy = .chosen(.low)
        let item = try #require(add(entry: "Buy filters @calls due:fri every day", details))
        #expect(item.title == "Buy filters" && item.area?.id == home.id)
        #expect(item.dueDate.map(LocalDate.init(day:)) == LocalDate(2026, 11, 2))
        #expect(item.contexts?.map(\.id) == [errands.id])
        #expect(item.repeatRule?.naturalText == "every 2 weeks" && item.repeatRule?.rrule == "FREQ=WEEKLY;INTERVAL=2")
        #expect(item.timeEstimate == .fifteenMinutes && item.energy == .low)
    }

    @Test func anEntrysDetailsChosenAsNoneWinOverItsTokens() throws {
        var details = CaptureDetails()
        details.project = .chosen(nil)
        details.due = .chosen(nil)
        details.contexts = .chosen([])
        details.repeats = .chosen(nil)
        let item = try #require(add(entry: "Ask about tiles #kitchen-refit @calls due:fri every week", details))
        #expect(item.title == "Ask about tiles" && item.parent == nil && item.dueDate == nil)
        #expect(item.contexts?.isEmpty == true && item.repeatRule == nil)
    }

    @Test func anEntryTakesTheListsAreaUnlessAnothersChosen() throws {
        let home = Area(name: "Home")
        let work = Area(name: "Work")
        context.insert(home)
        context.insert(work)
        let first = try #require(add(entry: "Fix the gate", area: home.id))
        var details = CaptureDetails()
        details.area = .chosen(work.id)
        let second = try #require(add(entry: "File the expenses", details, area: home.id))
        details.area = .chosen(nil)
        let third = try #require(add(entry: "Read the paper", details, area: home.id))
        #expect(first.area?.id == home.id && second.area?.id == work.id && third.area == nil)
    }

    @Test func anEntryGoesInTheListItsDefaultsChoose() throws {
        let defaults = CaptureDetails.list(.action, scheduled: Self.today, timeEstimate: .fifteenMinutes)
        let item = try #require(add(entry: "Book the MOT", defaults: defaults))
        #expect(item.bucket == .action && item.day(.scheduled) == Self.today && item.timeEstimate == .fifteenMinutes)
    }

    @Test func tokensAndChosenDetailsWinOverDefaults() throws {
        var details = CaptureDetails()
        details.bucket = .chosen(.someday)
        details.timeEstimate = .chosen(nil)
        let item = try #require(
            add(entry: "Renew the licence !fri", details, defaults: .list(.action, scheduled: Self.today, timeEstimate: .fifteenMinutes)))
        #expect(item.bucket == .someday && item.day(.scheduled) == LocalDate(2026, 10, 23) && item.timeEstimate == nil)
    }

    @Test func anEntryForWaitingIsWaitingForWhoeverIsNamed() throws {
        var details = CaptureDetails()
        details.waitingFor = .chosen("  Sam ")
        let named = try #require(add(entry: "Quote for the roof", details, defaults: .list(.waiting)))
        #expect(named.list == .waiting && named.waitingOn == "Sam")
        let unnamed = try #require(add(entry: "Invoice", defaults: .list(.waiting)))
        #expect(unnamed.list == .action && unnamed.waitingOn == nil)
    }

    @Test func aSubtasksEntryGoesAtTheEndOfItsTasksSubtasksWithItsDetails() throws {
        let home = Area(name: "Home")
        context.insert(home)
        let task = Item(title: "Paint the fence", list: .action)
        context.insert(task)
        task.area = home
        task.dueDate = LocalDate(2026, 11, 1).storedDate
        task.energy = .high
        let first = Item(title: "Buy paint", list: .action)
        context.insert(first)
        first.parent = task
        first.sortOrder = 5
        try context.save()
        let item = try #require(add(entry: "Sand it", defaults: .subtask(of: task)))
        #expect(item.parent === task && item.sortOrder == 6 && item.bucket == .action)
        #expect(item.area === home && item.day(.due) == LocalDate(2026, 11, 1) && item.energy == .high)
    }

    @Test func anEntryIsForWhoeverIsChosenAndASubtaskForWhoItsTaskIsFor() throws {
        var details = CaptureDetails()
        details.promisedTo = .chosen([" Priya ", "Sam", "priya"])
        let item = try #require(add(entry: "Send the report", details))
        #expect(item.promisedTo == ["Priya", "Sam"])
        let sub = try #require(add(entry: "Check the figures", defaults: .subtask(of: item)))
        #expect(sub.promisedTo == ["Priya", "Sam"])
    }

    @Test func aWaitingItemsSubtaskWaitsForTheSamePerson() throws {
        let item = Item(title: "Quote for the roof", list: .action)
        item.waitingOn = "Sam"
        context.insert(item)
        let sub = try #require(add(entry: "Chase the scaffolding", defaults: .subtask(of: item)))
        #expect(sub.parent === item && sub.waitingOn == "Sam" && sub.list == .waiting)
    }

    @Test func aReferenceItemsSubtaskIsANote() {
        let note = Item(title: "Boiler manual", list: .reference)
        context.insert(note)
        #expect(CaptureDetails.subtask(of: note).bucket == .chosen(.reference))
    }

    @Test func anEntryWithNoTitleAddsNothing() {
        #expect(add(entry: "\n  \n") == nil)
        #expect(add(entry: "@calls") == nil)
    }

    @Test func aReferenceNoteWithSubNotesCanBeNamedAndWhatsPutUnderItIsANote() throws {
        let manual = Item(title: "Boiler manual", list: .reference)
        context.insert(manual)
        let page = Item(title: "Fault codes", list: .reference)
        context.insert(page)
        page.parent = manual
        try context.save()
        let items = add("Servicing #boiler-manual")
        #expect(items.first?.title == "Servicing" && items.first?.parent === manual && items.first?.bucket == .reference)
    }

    @Test func linesKeepTheirOrder() throws {
        let items = add("one\ntwo\nthree")
        try context.save()
        let sorted = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.createdAt)])).filter { $0.bucket == .inbox }.map(\.title)
        #expect(sorted == items.map(\.title))
    }

    @Test func aFinishedProjectOrHiddenContextIsntNamed() throws {
        try context.context(named: "Errands").isHidden = true
        let items = add("Box things #old-move @errands")
        #expect(items.first?.title == "Box things #old-move @errands")
    }

    @Test func itemsCanBeAddedToAnotherList() {
        let someday = add("Learn the cello", bucket: .someday)
        #expect(someday.first?.bucket == .someday && someday.first?.scheduledDate == nil)
        let scheduled = add("Book the MOT\nRenew the TV licence !fri", bucket: .action, scheduled: Self.today)
        #expect(scheduled.allSatisfy { $0.bucket == .action })
        #expect(scheduled.map { $0.scheduledDate.map(LocalDate.init(day:)) } == [Self.today, LocalDate(2026, 10, 23)])
    }

    @Test func itemsTakeTheAreaTheyreAddedIn() throws {
        let area = Area(name: "Work")
        context.insert(area)
        let items = add("one\ntwo", area: area.id)
        #expect(items.allSatisfy { $0.area === area })
        #expect(add("three").first?.area == nil)
    }
}
