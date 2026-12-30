import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct JournalTests {
    let container: ModelContainer
    let context: ModelContext
    let calendar = HistoryRecorderTests.middayCalendar()

    init() throws {
        container = try TasksSchema.container(at: nil)
        context = ModelContext(container)
        try TasksSchema.seed(context)
    }

    var today: LocalDate { LocalDate(.now, in: calendar) }
    var boundary: DayBoundary { DayBoundary(minutes: 4 * 60) }

    func start() throws {
        try HistoryRecorder.record(in: container, calendar: calendar)
    }

    /// Records what's been saved, and gives every logged entry there is, in time order.
    @discardableResult
    func logged() throws -> [JournalEntry] {
        try HistoryRecorder.record(in: container, calendar: calendar)
        return try ModelContext(container).fetch(FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.at)])).filter { $0.kind == .logged }
    }

    func logged(_ item: Item) throws -> [JournalEntry] {
        try logged().filter { $0.itemID == item.id }
    }

    @discardableResult
    func saved(_ title: String, _ list: Bucket = .action, body: String = "") throws -> Item {
        let item = Item(title: title, list: list)
        item.body = body
        context.insert(item)
        try context.save()
        return item
    }

    // MARK: - Logging

    @Test func eachSaveIsLoggedWithWhatItSet() throws {
        try start()
        let item = try saved("Call the dentist")
        try logged()
        item.dueDate = LocalDate(2026, 12, 4).storedDate
        try context.save()
        try logged()
        item.waitingOn = "Sam"
        try context.save()
        let entries = try logged(item)
        #expect(entries.map(\.changes) == [[.made], [.due], [.waitingFor]])
        #expect(entries[0].values == [.made: JournalValue(text: "action")])
        #expect(entries[1].values == [.due: JournalValue(day: LocalDate(2026, 12, 4))])
        #expect(entries[2].values == [.waitingFor: JournalValue(text: "Sam")])
        #expect(entries.allSatisfy { $0.itemTitle == "Call the dentist" && $0.localDay == today && !$0.device.isEmpty })
    }

    /// An edit, and the value its logged entry keeps.
    nonisolated static let values: [(HistoryRecorderTests.Edit, JournalValue?)] = [
        (.title, JournalValue(text: "Call the dentist about Thursday")),
        (.notes, nil),
        (.list, JournalValue(text: "someday")),
        (.area, JournalValue(text: "Health")),
        (.task, JournalValue(text: "Look after my teeth")),
        (.contexts, JournalValue(texts: ["Calls"])),
        (.scheduled, JournalValue(day: LocalDate(2026, 12, 1))),
        (.due, JournalValue(day: LocalDate(2026, 12, 1))),
        (.hideUntil, JournalValue(day: LocalDate(2026, 12, 1))),
        (.followUp, JournalValue(day: LocalDate(2026, 12, 1))),
        (.waitingFor, JournalValue(text: "Sam")),
        (.promisedTo, JournalValue(texts: ["Priya"])),
        (.time, JournalValue(text: "short")),
        (.energy, JournalValue(text: "low")),
        (.oneAtATime, JournalValue(flag: true)),
        (.event, JournalValue(flag: true)),
        (.done, nil),
        (.dropped, nil),
        (.trashed, nil),
        (.attachments, JournalValue(texts: ["tooth.png"])),
        (.repeats, JournalValue(rule: RepeatRule(.afterCompletion(value: 6, unit: .month)))),
        (.raiseAt, JournalValue(texts: ["Team meeting"])),
    ]

    @Test(arguments: values)
    func anEditKeepsWhatItSet(_ edit: HistoryRecorderTests.Edit, _ value: JournalValue?) throws {
        try start()
        let item = try saved("Call the dentist")
        try logged()
        try edit.apply(to: item, in: context)
        item.modifiedAt = .now
        try context.save()
        let entry = try #require(try logged(item).last)
        #expect(entry.changes == [edit.change])
        #expect(entry.values[edit.change] == value)
    }

    @Test func everyEditIsInTheTable() {
        #expect(Set(Self.values.map(\.0)) == Set(HistoryRecorderTests.Edit.allCases))
    }

    @Test func aClearedDetailIsKeptAsCleared() throws {
        try start()
        let item = try saved("Call the dentist")
        item.dueDate = LocalDate(2026, 12, 4).storedDate
        try context.save()
        try logged()
        item.dueDate = nil
        try context.save()
        let entry = try #require(try logged(item).last)
        #expect(entry.values[.due]?.isCleared == true)
    }

    @Test func savesRecordedTogetherKeepTheValueOnTheLastToChangeIt() throws {
        try start()
        let item = try saved("Call the dentist")
        try logged()
        item.dueDate = LocalDate(2026, 12, 4).storedDate
        try context.save()
        item.dueDate = LocalDate(2026, 12, 11).storedDate
        try context.save()
        let entries = try logged(item).filter { $0.changes == [.due] }
        #expect(entries.count == 2)
        #expect(entries.first?.values[.due] == nil)
        #expect(entries.last?.values[.due] == JournalValue(day: LocalDate(2026, 12, 11)))
    }

    @Test func movingAnItemInItsListAloneIsntLogged() throws {
        try start()
        let item = try saved("Call the dentist")
        try logged()
        item.sortOrder = 5
        try context.save()
        #expect(try logged(item).map(\.changes) == [[.made]])
    }

    @Test func raisingAtAMeetingAndTakingItBackAreLogged() throws {
        try start()
        let item = try saved("Ask about the budget")
        let meeting = context.insertItem("Team meeting", .reference)
        meeting.calendarEventID = "team"
        _ = Raisings.add([item], at: meeting, in: context)
        let raising = try #require(item.raisings?.first)
        try context.save()
        try logged()
        raising.raisedAt = .now
        try context.save()
        try logged()
        raising.raisedAt = nil
        try context.save()
        let raised = try logged(item).filter { $0.changes == [.raised] }.map { $0.values[.raised] }
        #expect(raised == [JournalValue(texts: ["Team meeting"], flag: true), JournalValue(texts: ["Team meeting"], flag: false)])
    }

    @Test func aDeletedItemsEntryKeepsItsTitle() throws {
        try start()
        let item = try saved("Printer manual", .reference)
        let id = item.id
        try logged()
        context.delete(item)
        try context.save()
        let entries = try logged().filter { $0.itemID == id }
        #expect(entries.map(\.changes) == [[.made], [.deleted]])
        #expect(entries.last?.itemTitle == "Printer manual")
    }

    @Test func aSubtasksEntryNamesItsTask() throws {
        try start()
        let task = try saved("Kitchen renovation")
        let subtask = context.insertItem("Book the plumber", .action, under: task)
        try context.save()
        let entry = try #require(try logged(subtask).first)
        #expect(entry.taskID == task.id)
    }

    @Test func writtenEntriesArentLoggedAsChanges() throws {
        try start()
        let item = try saved("Call the dentist")
        try logged()
        Journal.write("Booked for Thursday.", about: item, in: context, boundary: boundary, calendar: calendar)
        try context.save()
        #expect(try logged(item).count == 1)
    }

    // MARK: - The notes' starting copy

    @Test func theFirstRecordingCopiesEveryItemsNotes() throws {
        try saved("Kitchen renovation", body: "Quotes from two contractors.")
        try saved("Call the dentist")
        try start()
        let records = try ModelContext(container).fetch(FetchDescriptor<ItemDay>())
        #expect(records.count == 1)
        let copy = try #require(records.first)
        #expect(copy.isCopy && copy.notes == "Quotes from two contractors." && copy.title == "Kitchen renovation")
        #expect(copy.localDay == today)
    }

    @Test func aStoreAlreadyRecordingCopiesItsNotesOnce() throws {
        try start()
        let state = try #require(try context.fetch(FetchDescriptor<HistoryState>()).first)
        state.notesCopied = false
        try saved("Kitchen renovation", body: "Quotes from two contractors.")
        try logged()
        try logged()
        let copies = try ModelContext(container).fetch(FetchDescriptor<ItemDay>()).filter(\.isCopy)
        #expect(copies.count == 1)
    }

    @Test func restoringABackupCopiesTheNotesAgain() throws {
        try start()
        try saved("Kitchen renovation", body: "Quotes from two contractors.")
        try logged()
        let folder = FileManager.default.temporaryDirectory.appending(path: "journal-restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FullExport.write(context, to: folder)
        try context.asUpkeep { try FullExport.restore(from: folder, into: context) }
        try logged()
        try logged()
        let copies = try ModelContext(container).fetch(FetchDescriptor<ItemDay>()).filter(\.isCopy)
        #expect(copies.count == 1)
        #expect(copies.first?.notes == "Quotes from two contractors.")
        #expect(try context.fetch(FetchDescriptor<HistoryState>()).first?.notesCopied == true)
    }

    @Test func aTokenTheStoresHistoryNoLongerReachesStartsTheRecordingAgain() throws {
        try start()
        let item = try saved("Kitchen renovation", body: "Quotes from two contractors.")
        try logged()
        try context.deleteHistory(HistoryDescriptor<DefaultHistoryTransaction>())
        item.title = "Kitchen refitted"
        try context.save()
        try HistoryRecorder.record(in: container, calendar: calendar)
        item.dueDate = LocalDate(2026, 12, 4).storedDate
        try context.save()
        let entries = try logged(item)
        #expect(entries.last?.changes == [.due])
        #expect(!entries.contains { $0.changes.contains(.title) }, "what was saved while the history was gone can't be known")
        #expect(try ModelContext(container).fetch(FetchDescriptor<ItemDay>()).contains { $0.isCopy && $0.itemID == item.id })
    }

    @Test func theCopyIsntADaysChangeToTheBoard() {
        let item = Item(title: "Kitchen renovation", list: .action)
        let copy = ItemDay()
        copy.itemID = item.id
        copy.localDay = LocalDate(2026, 11, 12)
        copy.list = .action
        copy.notes = "Quotes."
        let since = BoardAge.since(item, in: .actions, history: [copy], boundary: boundary, calendar: calendar)
        #expect(since == nil)
    }

    // MARK: - Reading

    func entry(
        _ item: UUID?, _ title: String, at: Date, device: String = "Mac", _ changes: [ItemDay.Change], _ values: [ItemDay.Change: JournalValue] = [:]
    )
        -> JournalEntry
    {
        let entry = JournalEntry()
        entry.kind = .logged
        entry.itemID = item
        entry.itemTitle = title
        entry.at = at
        entry.localDay = LocalDate(at, in: calendar)
        entry.device = device
        entry.changes = changes
        entry.values = values
        return entry
    }

    func record(_ item: UUID, on day: LocalDate, at: Date, device: String = "Mac", _ changes: [ItemDay.Change], notes: String?) -> ItemDay {
        let record = ItemDay()
        record.itemID = item
        record.localDay = day
        record.device = device
        record.firstChangeAt = at
        record.lastChangeAt = at
        record.changes = changes
        record.title = "Kitchen renovation"
        record.notes = notes
        return record
    }

    /// Midday on `day`, in the tests' calendar, and `minutes` after.
    func time(_ day: LocalDate, minutes: Int = 0) -> Date {
        day.date(in: calendar, hour: 12, minute: 0).addingTimeInterval(TimeInterval(minutes * 60))
    }

    let id = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    let day = LocalDate(2026, 11, 11)

    @Test func whatADetailWasComesFromTheEntryBefore() {
        let entries = [
            entry(id, "Kitchen renovation", at: time(LocalDate(2026, 11, 2)), [.due], [.due: JournalValue(day: LocalDate(2026, 11, 16))]),
            entry(id, "Kitchen renovation", at: time(day), [.due], [.due: JournalValue(day: LocalDate(2026, 11, 13))]),
        ]
        let lines = Journal.lines(entries: entries, history: [], on: [day])
        #expect(lines.count == 1)
        guard case .logged(_, let values, _) = lines.first?.content else { return #expect(Bool(false)) }
        #expect(values[.due] == JournalChange(now: JournalValue(day: LocalDate(2026, 11, 13)), was: JournalValue(day: LocalDate(2026, 11, 16))))
    }

    @Test func withNoEntryBeforeWhatItWasIsntKnown() {
        let entries = [entry(id, "Kitchen renovation", at: time(day), [.due], [.due: JournalValue(day: LocalDate(2026, 11, 13))])]
        guard case .logged(_, let values, _) = Journal.lines(entries: entries, history: [], on: [day]).first?.content else {
            return #expect(Bool(false))
        }
        #expect(values[.due]?.was == nil)
    }

    /// Minutes after the first entry, and whether the entry then is read with it.
    @Test(arguments: [(4, true), (5, true), (6, false)])
    func entriesCloseTogetherAreReadAsOne(_ minutes: Int, _ folds: Bool) {
        let entries = [
            entry(id, "Kitchen renovation", at: time(day), [.due], [.due: JournalValue(day: LocalDate(2026, 11, 13))]),
            entry(id, "Kitchen renovation", at: time(day, minutes: minutes), [.contexts], [.contexts: JournalValue(texts: ["Errands"])]),
        ]
        let lines = Journal.lines(entries: entries, history: [], on: [day])
        #expect(lines.count == (folds ? 1 : 2))
        if folds { #expect(lines.first?.changes == [.due, .contexts]) }
    }

    @Test func aRunOfEntriesFoldsFromEachToTheNext() {
        let entries = (0..<4).map { step in
            entry(id, "Kitchen renovation", at: time(day, minutes: step * 4), [.due], [.due: JournalValue(day: LocalDate(2026, 11, 13 + step))])
        }
        let lines = Journal.lines(entries: entries, history: [], on: [day])
        #expect(lines.count == 1)
        guard case .logged(_, let values, _) = lines.first?.content else { return #expect(Bool(false)) }
        #expect(values[.due]?.now == JournalValue(day: LocalDate(2026, 11, 16)))
        #expect(values[.due]?.was == nil)
    }

    @Test func anotherDevicesEntriesArentFoldedIn() {
        let entries = [
            entry(id, "Kitchen renovation", at: time(day), [.due]),
            entry(id, "Kitchen renovation", at: time(day, minutes: 1), device: "iPhone", [.contexts]),
        ]
        #expect(Journal.lines(entries: entries, history: [], on: [day]).count == 2)
    }

    @Test func theDaysNotesChangeIsOnItsLastChangeToThem() {
        let entries = [
            entry(id, "Kitchen renovation", at: time(day), [.notes]),
            entry(id, "Kitchen renovation", at: time(day, minutes: 60), [.notes]),
            entry(id, "Kitchen renovation", at: time(day, minutes: 120), [.due]),
        ]
        let history = [
            record(
                id, on: LocalDate(2026, 10, 28), at: time(LocalDate(2026, 10, 28)), [.notes], notes: "Quotes from two contractors.\nAsk about tiles"),
            record(id, on: day, at: time(day), [.notes, .due], notes: "Quotes from two contractors.\nTiles chosen: white, matte"),
        ]
        let lines = Journal.lines(entries: entries, history: history, on: [day])
        #expect(lines.count == 3)
        guard case .logged(_, _, let notes) = lines[1].content else { return #expect(Bool(false)) }
        #expect(
            notes?.lines == [.init(kind: .removed, text: "Ask about tiles"), .init(kind: .added, text: "Tiles chosen: white, matte")])
        guard case .logged(_, _, let none) = lines[0].content else { return #expect(Bool(false)) }
        #expect(none == nil)
    }

    @Test func theNotesAreComparedWithTheLatestCopyFromEitherDevice() {
        let history = [
            record(id, on: LocalDate(2026, 11, 2), at: time(LocalDate(2026, 11, 2)), [.notes], notes: "One"),
            record(id, on: LocalDate(2026, 11, 3), at: time(LocalDate(2026, 11, 3)), device: "iPhone", [.notes], notes: "One\nTwo"),
            record(id, on: day, at: time(day), [.notes], notes: "One\nTwo\nThree"),
        ]
        #expect(Journal.notesChange(on: day, history: history)?.lines == [.init(kind: .added, text: "Three")])
    }

    @Test func theStartingCopyIsComparedWithOnItsOwnDay() {
        let copy = record(id, on: day, at: time(day), [], notes: "Quotes.")
        let changed = record(id, on: day, at: time(day, minutes: 30), [.notes], notes: "Quotes.\nTiles.")
        #expect(copy.isCopy && !changed.isCopy)
        #expect(Journal.notesChange(on: day, history: [copy, changed])?.lines == [.init(kind: .added, text: "Tiles.")])
    }

    @Test func withNothingEarlierTheNotesAreShownWhole() {
        let history = [record(id, on: day, at: time(day), [.notes], notes: "Quotes.")]
        #expect(Journal.notesChange(on: day, history: history) == NotesChange(lines: [], whole: "Quotes."))
    }

    @Test func aDayRecordedBeforeTheJournalIsReadFromItsRecord() {
        let history = [record(id, on: day, at: time(day), [.made, .due, .order], notes: nil)]
        let lines = Journal.lines(entries: [], history: history, on: [day])
        #expect(lines.map(\.changes) == [[.made, .due]])
    }

    @Test func theJournalOfADayHasItsOwnEntriesAndEveryItems() throws {
        try start()
        let renovation = try saved("Kitchen renovation")
        Journal.write("Short day, at the dentist.", about: nil, in: context, boundary: boundary, calendar: calendar)
        Journal.write("Chose the tiles with Sam.", about: renovation, in: context, boundary: boundary, calendar: calendar)
        try context.save()
        try logged()
        let days = try Journal.days(DayRun(boundary.day(at: .now, in: calendar)), in: ModelContext(container))
        let lines = days.flatMap(\.lines)
        #expect(days.count == 1)
        #expect(lines.count == 3)
        #expect(lines.contains { $0.itemID == nil && $0.content == .written(entry: $0.id, text: "Short day, at the dentist.") })
        #expect(lines.contains { $0.itemID == renovation.id && $0.changes == [.made] })
        #expect(lines.contains { $0.itemID == renovation.id && $0.content == .written(entry: $0.id, text: "Chose the tiles with Sam.") })
    }

    @Test func theDaysBeforeAndAfterAreTheNearestWithSomethingInThem() throws {
        let item = UUID()
        for (day, text) in [(LocalDate(2026, 11, 2), "First"), (LocalDate(2026, 11, 9), "Second")] {
            let entry = Journal.write(text, about: nil, in: context, at: time(day), boundary: boundary, calendar: calendar)
            entry.localDay = day
        }
        context.insert(record(item, on: LocalDate(2026, 11, 5), at: time(LocalDate(2026, 11, 5)), [.due], notes: nil))
        try context.save()
        #expect(Journal.day(before: LocalDate(2026, 11, 9), in: context) == LocalDate(2026, 11, 5))
        #expect(Journal.day(before: LocalDate(2026, 11, 5), in: context) == LocalDate(2026, 11, 2))
        #expect(Journal.day(before: LocalDate(2026, 11, 2), in: context) == nil)
        #expect(Journal.day(after: LocalDate(2026, 11, 2), in: context) == LocalDate(2026, 11, 5))
        #expect(Journal.day(after: LocalDate(2026, 11, 6), in: context) == LocalDate(2026, 11, 9))
        #expect(Journal.day(after: LocalDate(2026, 11, 9), in: context) == nil)
    }

    @Test func theDaysBeforeAndAfterPassDaysWithOnlyCopiesOfNotes() throws {
        let item = UUID()
        for (day, text) in [(LocalDate(2026, 11, 2), "First"), (LocalDate(2026, 11, 9), "Second")] {
            let entry = Journal.write(text, about: nil, in: context, at: time(day), boundary: boundary, calendar: calendar)
            entry.localDay = day
        }
        for day in [LocalDate(2026, 11, 4), LocalDate(2026, 11, 6)] {
            context.insert(record(item, on: day, at: time(day), [], notes: "Measure the walls."))
        }
        try context.save()
        #expect(Journal.day(before: LocalDate(2026, 11, 9), in: context) == LocalDate(2026, 11, 2))
        #expect(Journal.day(after: LocalDate(2026, 11, 2), in: context) == LocalDate(2026, 11, 9))
        #expect(Journal.day(after: LocalDate(2026, 11, 9), in: context) == nil)
    }

    @Test func theDaysOfARunAreThoseWithSomethingInThem() throws {
        let days = [1, 2, 5, 9, 10].map { LocalDate(2026, 11, $0) }
        for day in [days[0], days[1], days[3], days[4]] {
            let entry = Journal.write("Done for the day.", about: nil, in: context, at: time(day), boundary: boundary, calendar: calendar)
            entry.localDay = day
        }
        context.insert(record(UUID(), on: days[2], at: time(days[2]), [.due], notes: nil))
        context.insert(record(UUID(), on: LocalDate(2026, 11, 4), at: time(LocalDate(2026, 11, 4)), [], notes: "Measure the walls."))
        try context.save()
        #expect(try Journal.filled(in: DayRun(from: days[1], to: days[3]), in: context) == [days[1], days[2], days[3]])
        #expect(try Journal.filled(in: DayRun(LocalDate(2026, 11, 4)), in: context).isEmpty, "only a copy of an item's notes")
    }

    @Test func severalDaysAreInOrderEachWithItsOwnLines() throws {
        let days = (2...6).map { LocalDate(2026, 11, $0) }
        for (day, text) in [(days[3], "Second"), (days[1], "First"), (days[4], "Too late")] {
            let entry = Journal.write(text, about: nil, in: context, at: time(day), boundary: boundary, calendar: calendar)
            entry.localDay = day
        }
        let item = UUID()
        context.insert(record(item, on: days[1], at: time(days[1]).addingTimeInterval(60), [.due], notes: nil))
        context.insert(record(item, on: days[2], at: time(days[2]), [], notes: "Measure the walls."))
        try context.save()
        let found = try Journal.days(DayRun(from: days[0], to: days[3]), in: context)
        #expect(found.map(\.day) == [days[1], days[3]], "days with nothing, or only a copy of notes, are left out")
        #expect(found.map(\.lines.count) == [2, 1])
        let rows = JournalRow.rows(of: found)
        #expect(rows.filter { !$0.isSelectable }.map(\.content) == [.day(days[1]), .day(days[3])])
        #expect(rows.count == 5 && Set(rows.map(\.id)).count == 5)
    }

    @Test func aTasksJournalHasItsSubtasksBeingAddedAndDone() throws {
        try start()
        let task = try saved("Kitchen renovation")
        let subtask = context.insertItem("Book the plumber", .action, under: task)
        subtask.dueDate = LocalDate(2026, 11, 13).storedDate
        try context.save()
        try logged()
        subtask.markDone()
        try context.save()
        try logged()
        let lines = try Journal.item(task.id, in: ModelContext(container))
        let subtasks = lines.filter { $0.itemID == subtask.id }
        #expect(subtasks.map(\.changes) == [[.made, .done]])
    }
}
