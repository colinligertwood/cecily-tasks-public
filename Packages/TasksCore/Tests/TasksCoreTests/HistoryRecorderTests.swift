import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct HistoryRecorderTests {
    let container: ModelContainer
    let context: ModelContext
    let calendar = Self.middayCalendar()

    init() throws {
        container = try TasksSchema.container(at: nil)
        context = ModelContext(container)
        try TasksSchema.seed(context)
    }

    /// A calendar whose time zone puts now at midday, well clear of a day boundary at 04:00.
    static func middayCalendar() -> Calendar {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: (12 - utc.component(.hour, from: .now)) * 3600)!
        return calendar
    }

    var today: LocalDate { LocalDate(.now, in: calendar) }

    /// Starts recording from the saves after now.
    func start() throws {
        try HistoryRecorder.record(in: container, calendar: calendar)
    }

    /// Records what's been saved, and gives every record there is.
    @discardableResult
    func recorded() throws -> [ItemDay] {
        try HistoryRecorder.record(in: container, calendar: calendar)
        return try ModelContext(container).fetch(FetchDescriptor<ItemDay>())
    }

    func records(of item: Item) throws -> [ItemDay] {
        try recorded().filter { $0.itemID == item.id }
    }

    @discardableResult
    func saved(_ title: String, _ list: Bucket = .action, body: String = "") throws -> Item {
        let item = Item(title: title, list: list)
        item.body = body
        context.insert(item)
        try context.save()
        return item
    }

    @Test func nothingSavedBeforeItStartsIsRecorded() throws {
        try saved("Call the dentist")
        try start()
        #expect(try recorded().isEmpty)
    }

    @Test func aNewItemIsRecordedAsMadeOnItsDay() throws {
        try start()
        let before = Date.now
        let item = try saved("Call the dentist")
        let record = try #require(try records(of: item).first)
        #expect(record.changes == [.made])
        #expect(record.title == "Call the dentist" && record.list == .action)
        #expect(record.localDay == today)
        #expect(!record.device.isEmpty)
        #expect(record.firstChangeAt == record.lastChangeAt && (record.firstChangeAt ?? .distantPast) >= before.addingTimeInterval(-1))
        #expect(record.notes == nil)
    }

    @Test func aNewItemsNotesAreKept() throws {
        try start()
        let item = try saved("Call the dentist", body: "Ask about Thursday.")
        let record = try #require(try records(of: item).first)
        #expect(record.changes == [.made, .notes] && record.notes == "Ask about Thursday.")
    }

    @Test func aDaysSavesMakeOneRecordWithTheLastNotes() throws {
        try start()
        let item = try saved("Call the dentist")
        try recorded()
        item.title = "Call the dentist about Thursday"
        try context.save()
        item.body = "Ask about the earlier time."
        try context.save()
        try recorded()
        item.body = "Ask about the earlier time, or Friday."
        try context.save()
        let records = try records(of: item)
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.changes == [.made, .title, .notes])
        #expect(record.title == "Call the dentist about Thursday" && record.notes == "Ask about the earlier time, or Friday.")
        #expect((record.firstChangeAt ?? .distantFuture) < (record.lastChangeAt ?? .distantPast))
    }

    /// An edit, and the change it's recorded as.
    enum Edit: String, CaseIterable, Sendable {
        case title, notes, list, area, task, contexts, scheduled, due, hideUntil, followUp, waitingFor, promisedTo, time, energy
        case oneAtATime, event, done, dropped, trashed, attachments, repeats, raiseAt

        @MainActor
        func apply(to item: Item, in context: ModelContext) throws {
            let day = LocalDate(2026, 12, 1).storedDate
            switch self {
            case .title: item.title = "Call the dentist about Thursday"
            case .notes: item.body = "Ask about Thursday."
            case .list: item.bucket = .someday
            case .area: item.area = context.insertArea("Health")
            case .task: item.parent = context.insertItem("Look after my teeth", .action)
            case .contexts: item.contexts = [try context.context(named: "Calls")]
            case .scheduled: item.scheduledDate = day
            case .due: item.dueDate = day
            case .hideUntil: item.hideUntil = day
            case .followUp: item.followUpDate = day
            case .waitingFor: item.waitingOn = "Sam"
            case .promisedTo: item.promisedTo = ["Priya"]
            case .time: item.timeEstimateRaw = "short"
            case .energy: item.energyRaw = "low"
            case .oneAtATime: item.isSequential = true
            case .event: item.calendarEventID = "dentist"
            case .done: item.markDone()
            case .dropped: item.status = .dropped
            case .trashed: item.trashedAt = .now
            case .attachments:
                let file = TasksCore.Attachment(filename: "tooth.png", contentType: "public.png", data: TestFiles.image(width: 4, height: 4))
                context.insert(file)
                file.item = item
            case .repeats: item.setRepeat(RepeatRule(.afterCompletion(value: 6, unit: .month)), text: "every 6 months", in: context)
            case .raiseAt:
                let meeting = context.insertItem("Team meeting", .reference)
                meeting.calendarEventID = "team"
                _ = Raisings.add([item], at: meeting, in: context)
            }
        }

        var change: ItemDay.Change { ItemDay.Change(rawValue: rawValue)! }
    }

    @Test(arguments: Edit.allCases)
    func anEditIsRecordedAsItsChange(_ edit: Edit) throws {
        try start()
        let item = try saved("Call the dentist")
        try recorded()
        try edit.apply(to: item, in: context)
        item.modifiedAt = .now
        try context.save()
        #expect(try records(of: item).map(\.changes) == [[.made, edit.change]])
    }

    /// Each save is recorded before the next, as they are while the app runs.
    @Test func openedAgainAndPutBackAreRecordedAsThey() throws {
        try start()
        let item = try saved("Call the dentist")
        item.markDone()
        try context.save()
        try recorded()
        item.reopen()
        item.trashedAt = .now
        try context.save()
        try recorded()
        item.trashedAt = nil
        try context.save()
        #expect(try records(of: item).map(\.changes) == [[.made, .done, .reopened, .trashed, .putBack]])
    }

    @Test func aDetailChangedInSavesRecordedTogetherIsRecordedAsItIsNow() throws {
        try start()
        let item = try saved("Call the dentist")
        item.trashedAt = .now
        try context.save()
        item.trashedAt = nil
        try context.save()
        #expect(try records(of: item).map(\.changes) == [[.made, .putBack]])
    }

    @Test func aRepeatsNextCopyIsntRecordedAsMade() throws {
        let item = try context.insertRepeating("Put the bins out", RepeatRule(.schedule(try Recurrence(rrule: "FREQ=WEEKLY;BYDAY=TU"))))
        try start()
        _ = Clarifier.toggleDone([item], today: today, in: context)
        try context.save()
        let records = try recorded()
        #expect(try context.copy(of: item) != nil)
        #expect(records.map(\.itemID) == [item.id])
        #expect(records.map(\.changes) == [[.done]])
    }

    @Test func onlyThePersonsSavesAndTheShareExtensionsAreRecorded() throws {
        try start()
        for (title, author) in [
            ("Mine", nil), ("From another device", TasksSync.author), ("Restored", HistoryRecorder.upkeep), ("Shared", OutsideSaves.author),
        ] {
            let other = ModelContext(container)
            other.author = author
            other.insert(Item(title: title, list: .inbox))
            try other.save()
        }
        #expect(Set(try recorded().map(\.title)) == ["Mine", "Shared"])
    }

    func saves() throws -> Int {
        try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).count
    }

    @Test func savesItLeavesOutDontMakeItSave() throws {
        try start()
        let synced = ModelContext(container)
        synced.author = TasksSync.author
        synced.insert(Item(title: "From another device", list: .inbox))
        try synced.save()
        let before = try saves()
        try recorded()
        #expect(try saves() == before)
    }

    @Test func readingPastManySavesItLeavesOutNotesHowFarItsRead() throws {
        try start()
        let synced = ModelContext(container)
        synced.author = TasksSync.author
        for index in 0..<HistoryRecorder.readPast {
            synced.insert(Item(title: "From another device \(index)", list: .inbox))
            try synced.save()
        }
        let before = try saves()
        try recorded()
        try recorded()
        #expect(try saves() == before + 1)
    }

    @Test func upkeepNamesTheContextsSavesOnlyWhileItRuns() throws {
        try start()
        context.asUpkeep {
            context.insert(Item(title: "Restored", list: .inbox))
            try? context.save()
        }
        try saved("Mine")
        #expect(try recorded().map(\.title) == ["Mine"])
        #expect(context.author == nil)
    }

    @Test func recordingAgainChangesNothing() throws {
        try start()
        try saved("Call the dentist")
        let first = try recorded().map(\.modifiedAt)
        #expect(try HistoryRecorder.record(in: container, calendar: calendar) == 0)
        #expect(try recorded().map(\.modifiedAt) == first)
    }

    @Test func aDeletedItemKeepsItsRecordAndTitle() throws {
        try start()
        let item = try saved("Old receipt", .reference)
        let id = item.id
        try recorded()
        context.delete(item)
        try context.save()
        let records = try recorded().filter { $0.itemID == id }
        #expect(records.map(\.changes) == [[.made, .deleted]])
        #expect(records.map(\.title) == ["Old receipt"])
    }

    @Test func anItemWithNoRecordLeavesNoneWhenDeleted() throws {
        let item = try saved("Old receipt", .reference)
        try start()
        context.delete(item)
        try context.save()
        #expect(try recorded().isEmpty)
    }

    @Test func raisingAtAMeetingNamesTheMeetingUntilItsTakenBack() throws {
        let meeting = try saved("Team meeting", .reference)
        meeting.calendarEventID = "team"
        let item = try saved("Holiday dates")
        _ = Raisings.add([item], at: meeting, in: context)
        try context.save()
        try start()
        _ = Raisings.toggleRaised(item, at: meeting, in: context)
        try context.save()
        let raised = try #require(try records(of: item).first)
        #expect(raised.changes == [.raised] && raised.meetings == ["Team meeting"])

        _ = Raisings.toggleRaised(item, at: meeting, in: context)
        try context.save()
        let takenBack = try #require(try records(of: item).first)
        #expect(takenBack.changes.isEmpty && takenBack.meetings.isEmpty)
    }

    @Test func movingAnItemInItsListAloneMakesNoRecord() throws {
        let item = try saved("Call the dentist")
        try start()
        item.sortOrder = 5
        try context.save()
        #expect(try recorded().isEmpty)
    }

    @Test func theDayFollowsTheStoresBoundary() throws {
        let settings = try #require(try context.fetch(FetchDescriptor<AppSettings>()).first)
        settings.dayBoundaryTime = 14 * 60
        try context.save()
        try start()
        let item = try saved("Late-night email")
        #expect(try records(of: item).map(\.localDay) == [today.adding(days: -1)])
    }

    @Test func anotherDevicesRecordForTheDayIsKeptApart() throws {
        try start()
        let item = try saved("Call the dentist")
        let synced = ModelContext(container)
        synced.author = TasksSync.author
        let theirs = ItemDay()
        theirs.id = ItemDay.id(item: item.id, day: today, device: "iPhone")
        theirs.itemID = item.id
        theirs.localDay = today
        theirs.device = "iPhone"
        theirs.changes = [.notes]
        synced.insert(theirs)
        try synced.save()
        item.title = "Call the dentist about Thursday"
        try context.save()
        let records = try records(of: item)
        #expect(records.count == 2)
        #expect(records.first { $0.device == "iPhone" }?.changes == [.notes])
        #expect(records.first { $0.device != "iPhone" }?.changes == [.made, .title])
    }

    @Test func aSubtaskRecordsItsTaskAndTheTaskItsSubtasks() throws {
        let home = context.insertArea("Home")
        let task = context.insertItem("Move house", .action, area: home)
        let step = context.insertItem("Book the van", .action)
        try context.save()
        try start()
        step.parent = task
        try context.save()
        let records = try recorded()
        let stepRecord = try #require(records.first { $0.itemID == step.id })
        #expect(stepRecord.changes == [.task] && stepRecord.taskTitle == "Move house" && stepRecord.areaName == "Home")
        #expect(records.first { $0.itemID == task.id }?.changes == [.subtasks])
    }
}
