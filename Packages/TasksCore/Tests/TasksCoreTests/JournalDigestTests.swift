import Foundation
import Testing

@testable import TasksCore

struct JournalDigestTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    let day = LocalDate(2026, 11, 11)
    let kitchen = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    let ink = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    let plumber = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    let words = JournalWords(year: 2026, calendar: Self.calendar, locale: Locale(identifier: "en_US"))

    func at(_ hour: Int, _ minute: Int = 0) -> Date { day.date(in: Self.calendar, hour: hour, minute: minute) }

    func logged(
        _ item: UUID, _ title: String, at time: Date, _ changes: [ItemDay.Change], _ values: [ItemDay.Change: JournalChange] = [:],
        notes: NotesChange? = nil
    ) -> JournalLine {
        JournalLine(
            id: UUID(), itemID: item, title: title, at: time, day: day, device: "Mac",
            content: .logged(changes: changes, values: values, notes: notes))
    }

    func written(_ item: UUID?, _ title: String, at time: Date, _ text: String) -> JournalLine {
        JournalLine(id: UUID(), itemID: item, title: title, at: time, day: day, device: "Mac", content: .written(entry: UUID(), text: text))
    }

    func record(_ item: UUID, area: String?, list: Bucket) -> ItemDay {
        let record = ItemDay()
        record.itemID = item
        record.localDay = day
        record.lastChangeAt = at(23)
        record.changes = [.due]
        record.areaName = area
        record.list = list
        return record
    }

    @Test func eachItemIsOneGroupAtItsLastChange() {
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9, 40), [.due]),
            logged(ink, "Order printer ink", at: at(12, 30), [.contexts]),
            written(kitchen, "Kitchen refitted", at: at(11, 15), "Chose the tiles."),
        ]
        let groups = JournalDigest.groups(lines, history: []).groups
        #expect(groups.map(\.title) == ["Kitchen refitted", "Order printer ink"])
        #expect(groups.first?.last == at(11, 15))
        #expect(groups.first?.written.map(\.text) == ["Chose the tiles."])
    }

    @Test func theDaysOwnEntriesStandApart() {
        let lines = [written(nil, "", at: at(17, 50), "Short day."), logged(kitchen, "Kitchen refitted", at: at(9), [.done])]
        let digest = JournalDigest.groups(lines, history: [])
        #expect(digest.days.count == 1)
        #expect(digest.groups.map(\.itemID) == [kitchen])
    }

    @Test func changesThatMatterAreToldAndTheRestOnlyNamed() {
        let due = JournalChange(now: JournalValue(day: LocalDate(2026, 11, 13)), was: JournalValue(day: LocalDate(2026, 11, 16)))
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9), [.contexts, .due, .order], [.due: due]),
            logged(kitchen, "Kitchen refitted", at: at(10), [.time, .done]),
        ]
        let group = JournalDigest.groups(lines, history: []).groups[0]
        #expect(group.changes == [.init(change: .due, value: due), .init(change: .done, value: nil)])
        #expect(group.mundane == [.contexts, .time])
        #expect(!group.isQuiet)
        #expect(words.also(group.mundane) == "Also changed its contexts and time.")
    }

    @Test func aDetailChangedTwiceSaysWhatItWasFirst() {
        let lines = [
            logged(
                kitchen, "Kitchen refitted", at: at(9), [.due],
                [.due: JournalChange(now: JournalValue(day: LocalDate(2026, 11, 14)), was: JournalValue(day: LocalDate(2026, 11, 16)))]),
            logged(
                kitchen, "Kitchen refitted", at: at(15), [.due],
                [.due: JournalChange(now: JournalValue(day: LocalDate(2026, 11, 13)), was: JournalValue(day: LocalDate(2026, 11, 14)))]),
        ]
        let value = JournalDigest.groups(lines, history: []).groups[0].changes[0].value
        #expect(value == JournalChange(now: JournalValue(day: LocalDate(2026, 11, 13)), was: JournalValue(day: LocalDate(2026, 11, 16))))
    }

    @Test func anItemWithOnlySmallChangesIsQuiet() {
        let group = JournalDigest.groups([logged(ink, "Order printer ink", at: at(12, 30), [.contexts, .time])], history: []).groups[0]
        #expect(group.isQuiet)
    }

    @Test func linesAddedToTheNotesMatterAndLinesTakenOutAreCounted() {
        let notes = NotesChange(lines: [.init(kind: .removed, text: "Ask about tiles"), .init(kind: .added, text: "Tiles chosen")], whole: nil)
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.notes], notes: notes)], history: []).groups[0]
        #expect(group.added == ["Tiles chosen"] && group.removed == 1)
        #expect(group.mundane.isEmpty && !group.isQuiet)
    }

    @Test func notesOnlyTakenFromAreOnlyNamed() {
        let notes = NotesChange(lines: [.init(kind: .removed, text: "Ask about tiles")], whole: nil)
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.notes], notes: notes)], history: []).groups[0]
        #expect(group.added.isEmpty && group.mundane == [.notes] && group.isQuiet)
    }

    @Test func notesWithNothingEarlierAreAddedWhole() {
        let notes = NotesChange(lines: [], whole: "Quotes.\n\nTwo contractors.")
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.made, .notes], notes: notes)], history: []).groups[0]
        #expect(group.added == ["Quotes.", "Two contractors."])
    }

    @Test func aGroupSaysWhereTheItemWasAndWhetherItsGone() {
        let lines = [logged(kitchen, "Kitchen refitted", at: at(9), [.trashed]), logged(kitchen, "Kitchen refitted", at: at(9, 5), [.deleted])]
        let group = JournalDigest.groups(lines, history: [record(kitchen, area: "Home", list: .action)]).groups[0]
        #expect(group.place == "Home · Tasks")
        #expect(group.isGone)
    }

    @Test func aTasksSubtasksGoInItsGroups() {
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9), [.due]),
            logged(plumber, "Book the plumber", at: at(9, 2), [.made, .scheduled]),
        ]
        let groups = JournalDigest.groups(lines, history: [], owner: kitchen).groups
        #expect(groups.count == 1)
        #expect(groups[0].subtasks == [.init(title: "Book the plumber", change: .made)])
        #expect(words.subtasks(["Book the plumber", "Order tiles"], .made) == "Added: Book the plumber and Order tiles.")
    }

    /// A day's changes to whether an item is done or in the Trash, in the order they were made,
    /// and what's said of them.
    nonisolated static let outcomes: [([ItemDay.Change], [ItemDay.Change])] = [
        ([.reopened, .trashed, .deleted], [.deleted]),
        ([.trashed, .deleted], [.deleted]),
        ([.done, .reopened], [.reopened]),
        ([.reopened, .done], [.done]),
        ([.trashed, .putBack], []),
        ([.putBack, .trashed], [.trashed]),
        ([.trashed, .putBack, .trashed], [.trashed]),
        ([.done, .trashed], [.done, .trashed]),
        ([.dropped], [.dropped]),
    ]

    @Test(arguments: outcomes)
    func laterChangesTakeThePlaceOfEarlierOnes(_ events: [ItemDay.Change], _ said: [ItemDay.Change]) {
        let lines = events.enumerated().map { index, change in logged(kitchen, "Kitchen refitted", at: at(9, index), [change]) }
        let group = JournalDigest.groups(lines, history: []).groups[0]
        #expect(group.changes.map(\.change) == said)
        #expect(group.isGone == said.contains(.deleted))
    }

    @Test func aDayRecordsChangesAreTakenInTheirOrder() {
        let line = logged(kitchen, "Kitchen refitted", at: at(11, 15), [.reopened, .trashed, .deleted])
        #expect(JournalDigest.groups([line], history: []).groups[0].changes.map(\.change) == [.deleted])
    }

    @Test func theSameActionOnSeveralItemsInOneSaveIsOneRow() {
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9), [.trashed]),
            logged(ink, "Order printer ink", at: at(9), [.trashed, .contexts]),
            logged(plumber, "Book the plumber", at: at(10), [.trashed]),
        ]
        let rows = JournalDigest.lines(JournalDigest.groups(lines, history: []).groups)
        #expect(rows.count == 2)
        guard case .several(let groups) = rows.first else { return #expect(Bool(false)) }
        #expect(Set(groups.map(\.title)) == ["Kitchen refitted", "Order printer ink"])
    }

    @Test func itemsSetToDifferentValuesOrWrittenAboutStayApart() {
        let due = { (day: Int) in [ItemDay.Change.due: JournalChange(now: JournalValue(day: LocalDate(2026, 11, day)))] }
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9), [.due], due(13)),
            logged(ink, "Order printer ink", at: at(9), [.due], due(14)),
            logged(plumber, "Book the plumber", at: at(9), [.due], due(14)),
            written(plumber, "Book the plumber", at: at(9), "Called twice."),
        ]
        let rows = JournalDigest.lines(JournalDigest.groups(lines, history: []).groups)
        #expect(rows.count == 3)
    }

    @Test func smallChangesInOneSaveAreOneRow() {
        let lines = [logged(kitchen, "Kitchen refitted", at: at(9), [.contexts]), logged(ink, "Order printer ink", at: at(9), [.time])]
        let rows = JournalDigest.lines(JournalDigest.groups(lines, history: []).groups)
        guard rows.count == 1, case .several(let groups) = rows[0] else { return #expect(Bool(false)) }
        #expect(groups.allSatisfy { $0.isQuiet })
    }

    @Test func theDatesTakenOffAnItemMovedToSomedayArentSaid() {
        let values: [ItemDay.Change: JournalChange] = [
            .list: JournalChange(now: JournalValue(text: "someday")), .due: JournalChange(now: .cleared), .scheduled: JournalChange(now: .cleared),
        ]
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.list, .scheduled, .due], values)], history: []).groups[0]
        #expect(group.changes.map(\.change) == [.list])
    }

    @Test func aDateSetOnAnItemMovedToSomedayIsSaid() {
        let values: [ItemDay.Change: JournalChange] = [
            .list: JournalChange(now: JournalValue(text: "someday")), .due: JournalChange(now: JournalValue(day: LocalDate(2027, 1, 4))),
        ]
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.list, .due], values)], history: []).groups[0]
        #expect(group.changes.map(\.change) == [.list, .due])
    }

    @Test func anItemScheduledIsntAlsoSaidToBePutInActionsOrNoLongerWaiting() {
        let values: [ItemDay.Change: JournalChange] = [
            .list: JournalChange(now: JournalValue(text: "action"), was: JournalValue(text: "inbox")),
            .scheduled: JournalChange(now: JournalValue(day: LocalDate(2026, 11, 11))), .waitingFor: JournalChange(now: .cleared),
        ]
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.list, .scheduled, .waitingFor], values)], history: [])
            .groups[0]
        #expect(group.changes.map(\.change) == [.scheduled])
    }

    @Test func anItemMovedToActionsWithoutBeingScheduledSaysSo() {
        let values: [ItemDay.Change: JournalChange] = [.list: JournalChange(now: JournalValue(text: "action"), was: JournalValue(text: "inbox"))]
        let group = JournalDigest.groups([logged(kitchen, "Kitchen refitted", at: at(9), [.list], values)], history: []).groups[0]
        #expect(group.changes.map(\.change) == [.list])
    }
}

extension JournalDigestTests {
    @Test func aDaysRowsAreItsOwnEntriesAndEachItemUnderItsTitleInTimeOrder() {
        let lines = [
            logged(kitchen, "Kitchen refitted", at: at(9), [.due]),
            written(kitchen, "Kitchen refitted", at: at(10), "Chose the tiles."),
            written(nil, "", at: at(11), "Short day."),
            logged(ink, "Order printer ink", at: at(12), [.contexts]),
            logged(plumber, "Book the plumber", at: at(12), [.time]),
            written(nil, "", at: at(17), "Home early."),
        ]
        let rows = JournalRow.rows(lines, history: [], kind: .days(DayRun(day)))
        guard rows.count == 5 else { return #expect(rows.count == 5) }
        guard case .written(_, _, "Chose the tiles.", let heading?) = rows[0].content else { return #expect(Bool(false)) }
        #expect(heading.itemID == kitchen && rows[0].hasRoomAbove)
        #expect(rows[1].content == .changes(heading, showsTitle: false) && !rows[1].hasRoomAbove)
        #expect(rows[2].content == .written(id: rows[2].writtenID!, at: at(11), text: "Short day.", heading: nil))
        guard case .several(let groups) = rows[3].content else { return #expect(Bool(false)) }
        #expect(Set(groups.map(\.itemID)) == [ink, plumber])
        #expect(rows[4].content == .written(id: rows[4].writtenID!, at: at(17), text: "Home early.", heading: nil))
        #expect(rows.map(\.hasRoomBelow) == [false, true, true, true, true])
    }

    @Test func anItemsRowsAreItsDaysInTimeOrderEachUnderItsDay() {
        let earlier = LocalDate(2026, 11, 10)
        var first = logged(kitchen, "Kitchen refitted", at: earlier.date(in: Self.calendar, hour: 9, minute: 0), [.made])
        first = JournalLine(id: first.id, itemID: kitchen, title: first.title, at: first.at, day: earlier, device: "Mac", content: first.content)
        let rows = JournalRow.rows([first, logged(kitchen, "Kitchen refitted", at: at(9), [.due])], history: [], kind: .item(kitchen))
        #expect(rows.map(\.content).compactMap { if case .day(let day) = $0 { day } else { nil } } == [earlier, day])
        #expect(rows.filter(\.isSelectable).count == 2 && !rows[0].isSelectable)
    }

    @Test func aRowCopiesAsItsTimeThenWhatItSays() throws {
        let rows = JournalRow.rows([written(kitchen, "Kitchen refitted", at: at(10), "**Chose** the tiles.")], history: [], kind: .days(DayRun(day)))
        let text = try #require(rows.first).text(words: words)
        #expect(text.hasPrefix(words.time(at(10))))
        #expect(text.hasSuffix("Kitchen refitted\n**Chose** the tiles."))
    }

    @Test func theNotesCountsReadAfterTheLinesShownOrAlone() {
        #expect(words.notesCounts(notShown: 11, takenOut: 1, afterLines: true) == "and 11 more lines, and 1 line taken out")
        #expect(words.notesCounts(notShown: 0, takenOut: 2, afterLines: false) == "2 lines taken out")
        #expect(words.notesCounts(notShown: 0, takenOut: 0, afterLines: true) == nil)
    }
}
