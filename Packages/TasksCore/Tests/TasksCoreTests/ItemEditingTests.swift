import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct ItemEditingTests {
    static let then = Date(timeIntervalSince1970: 1_000_000)
    static let now = Date(timeIntervalSince1970: 2_000_000)
    let context: ModelContext

    init() throws {
        context = try .inMemory(seeded: true)
    }

    func item(_ bucket: Bucket = .action) -> Item {
        let item = Item(title: "Insurance", list: bucket)
        item.modifiedAt = Self.then
        context.insert(item)
        return item
    }

    @Test(arguments: [
        (Bucket.inbox, [ItemField.due, .scheduled, .repeats, .hideUntil, .promisedTo, .contexts, .area, .project, .fromMeeting, .raiseAt]),
        (.action, [.due, .scheduled, .repeats, .hideUntil, .promisedTo, .contexts, .timeEstimate, .energy, .area, .project, .fromMeeting, .raiseAt]),
        (.waiting, [.due, .followUp, .repeats, .hideUntil, .waitingFor, .promisedTo, .area, .project, .fromMeeting, .raiseAt]),
        (.someday, [.hideUntil, .area, .project, .fromMeeting, .raiseAt]),
        (.reference, [.hideUntil, .meeting, .area, .project, .raiseAt]),
        (.trash, []),
    ])
    func fieldsFollowTheList(bucket: Bucket, fields: [ItemField]) {
        #expect(item(bucket).editableFields == fields)
    }

    @Test func anItemIsForEachPersonAddedOnce() {
        let item = item()
        item.setPromisedTo("  Priya ", true, at: Self.now)
        item.setPromisedTo("Sam", true)
        item.setPromisedTo("priya", true)
        item.setPromisedTo(" ", true)
        #expect(item.promisedTo == ["Priya", "Sam"] && item.modifiedAt > Self.then)
        item.setPromisedTo("PRIYA", false)
        #expect(item.promisedTo == ["Sam"])
        item.setPromisedTo([" Alex ", "", "alex", "Jo"])
        #expect(item.promisedTo == ["Alex", "Jo"])
        item.setPromisedTo([])
        #expect(item.promisedTo.isEmpty)
    }

    nonisolated static let inReference: [ItemField] = [.meeting, .area, .project, .raiseAt]
    nonisolated static let outOfReference = ItemField.allCases.filter { $0 != .meeting }

    @Test(arguments: Bucket.allCases)
    func theInspectorOffersANotesDetailsInReferenceAndEveryOtherOneOutOfIt(bucket: Bucket) {
        #expect(item(bucket).inspectableFields == (bucket == .reference ? Self.inReference : Self.outOfReference))
    }

    @Test(arguments: [(Bucket.reference, inReference), (.action, outOfReference), (.inbox, outOfReference)])
    func inTheTrashTheInspectorOffersTheFieldsOfItsList(bucket: Bucket, fields: [ItemField]) {
        let item = item(bucket)
        item.trashedAt = Self.then
        #expect(item.inspectableFields == fields)
    }

    @Test func aNotesDatesAreKeptButCountForNothingWhileItsANote() {
        let today = LocalDate(2026, 11, 14)
        let note = item(.reference)
        note.dueDate = LocalDate(2026, 11, 1).storedDate
        note.hideUntil = LocalDate(2026, 12, 1).storedDate
        #expect(note.day(.due) == nil && !note.isOverdue(.due, today: today) && !note.isHidden(today: today))
        #expect(Timeline.placements([note], today: today, doneSince: nil).isEmpty)
        note.bucket = .action
        #expect(note.day(.due) == LocalDate(2026, 11, 1) && note.isOverdue(.due, today: today) && note.isHidden(today: today))
    }

    @Test func theGroupsHoldEveryFieldOnceInTheRowsOrder() {
        #expect(ItemField.Group.allCases.flatMap(\.fields) == ItemField.allCases)
        #expect(ItemField.Group.allCases == [.when, .who, .doing, .belongs])
        #expect(ItemField.Group.when.fields == [.due, .scheduled, .followUp, .repeats, .hideUntil, .meeting])
        #expect(ItemField.Group.who.fields == [.waitingFor, .promisedTo])
        #expect(ItemField.Group.belongs.fields == [.area, .project, .fromMeeting, .raiseAt])
    }

    @Test func fieldsKeepTheRowsOrder() {
        for bucket in Bucket.allCases {
            let fields = item(bucket).editableFields
            #expect(fields == ItemField.allCases.filter(fields.contains))
        }
    }

    @Test(arguments: [ItemField.due, .scheduled, .followUp, .hideUntil])
    func aDayIsSetAndCleared(field: ItemField) {
        let item = item()
        item.setDay(LocalDate(2026, 10, 23), for: field, at: Self.now)
        #expect(item.day(field) == LocalDate(2026, 10, 23))
        #expect(item.modifiedAt == Self.now)
        item.setDay(nil, for: field)
        #expect(item.day(field) == nil)
    }

    @Test(arguments: Setter.all)
    func modifiedAtChangesOnlyWithTheValue(setter: Setter) throws {
        let edit = try setter.make(context)
        edit.set(false, Self.now)
        #expect(edit.modifiedAt() == .distantPast && !edit.isChanged(), "the value it has")
        edit.set(true, Self.now)
        #expect(edit.modifiedAt() == Self.now && edit.isChanged(), "a new value")
    }

    @Test(arguments: [Bucket.inbox, .action])
    func startingTodayFilesInActionsAndShowsAHiddenItem(bucket: Bucket) {
        let today = LocalDate(2026, 10, 26)
        let item = item(bucket)
        item.scheduledDate = LocalDate(2026, 11, 2).storedDate
        item.hideUntil = LocalDate(2026, 10, 30).storedDate
        item.start(on: today, in: .current, at: Self.now)
        #expect(item.bucket == .action && item.day(.scheduled) == today && item.hideUntil == nil)
        #expect(item.scheduledTime == nil && item.modifiedAt == Self.now)
    }

    @Test func startingTodayKeepsTheTimeOfDayAcrossADaylightSavingChange() {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        let item = item()
        item.scheduledDate = LocalDate(2026, 10, 20).storedDate
        item.scheduledTime = LocalDate(2026, 10, 20).date(in: london, hour: 14, minute: 30)
        item.start(on: LocalDate(2026, 10, 26), in: london, at: Self.now)
        #expect(item.scheduledTime == LocalDate(2026, 10, 26).date(in: london, hour: 14, minute: 30))
        #expect(london.dateComponents([.hour, .minute], from: item.scheduledTime!) == DateComponents(hour: 14, minute: 30))
    }

    @Test func startingTodayKeepsAnEarlierHideUntilAndLeavesATodayItemAlone() {
        let today = LocalDate(2026, 10, 26)
        let item = item()
        item.scheduledDate = today.storedDate
        item.hideUntil = LocalDate(2026, 10, 1).storedDate
        item.start(on: today, in: .current, at: Self.now)
        #expect(item.day(.hideUntil) == LocalDate(2026, 10, 1) && item.modifiedAt == Self.then)
    }

    @Test func startingOnALaterDayShowsOnlyWhatsHiddenPastIt() {
        let item = item(.inbox)
        item.hideUntil = LocalDate(2026, 11, 5).storedDate
        item.start(on: LocalDate(2026, 11, 9), in: .current, at: Self.now)
        #expect(item.bucket == .action && item.day(.scheduled) == LocalDate(2026, 11, 9) && item.day(.hideUntil) == LocalDate(2026, 11, 5))
        item.start(on: LocalDate(2026, 11, 2), in: .current, at: Self.now)
        #expect(item.day(.scheduled) == LocalDate(2026, 11, 2) && item.hideUntil == nil)
    }

    @Test(arguments: [Bucket.waiting, .someday, .reference, .trash])
    func onlyTheInboxAndActionsStartToday(bucket: Bucket) {
        let item = item(bucket)
        #expect(!item.canStart)
        item.start(on: LocalDate(2026, 10, 26), in: .current, at: Self.now)
        #expect(item.list == bucket && item.scheduledDate == nil && item.modifiedAt == Self.then)
    }

    @Test func notesAndDoneItemsDontStartToday() {
        let note = item()
        note.bucket = .reference
        let done = item()
        done.status = .done
        let parent = item()
        let subtask = item()
        subtask.parent = parent
        #expect(![note, done].contains { $0.canStart })
        #expect(parent.canStart && subtask.canStart)
    }

    @Test func aContextIsToggled() throws {
        let item = item()
        let calls = try context.context(named: "Calls")
        item.toggle(calls, at: Self.now)
        #expect(item.contexts?.map(\.name) == ["Calls"])
        #expect(item.modifiedAt == Self.now)
        item.toggle(calls)
        #expect(item.contexts?.isEmpty == true)
    }

    @Test func waitingForIsTrimmedAndBlankClearsIt() {
        let item = item(.waiting)
        item.setWaitingFor("  Sam ", at: Self.now)
        #expect(item.waitingOn == "Sam")
        item.setWaitingFor("")
        #expect(item.waitingOn == nil)
    }
}

/// A setter on a record last changed in the distant past. `set(false, now)` gives it the value
/// it has and `set(true, now)` a new one; `isChanged` says whether it has the new one.
struct Setter: CustomTestStringConvertible, Sendable {
    typealias Edit = (set: (Bool, Date) -> Void, isChanged: () -> Bool, modifiedAt: () -> Date)

    let testDescription: String
    let make: @MainActor @Sendable (ModelContext) throws -> Edit

    /// A setter on an item in Actions titled Insurance, with nothing else set.
    static func item(
        _ name: String, _ set: @escaping @MainActor @Sendable (Item, Bool, Date) -> Void, isChanged: @escaping @MainActor @Sendable (Item) -> Bool
    ) -> Setter {
        Setter(testDescription: name) { context in
            let item = Item(title: "Insurance", list: .action)
            context.insert(item)
            item.modifiedAt = .distantPast
            return ({ set(item, $0, $1) }, { isChanged(item) }, { item.modifiedAt })
        }
    }

    static let all: [Setter] = [
        item("title", { $0.setTitle($1 ? "Car insurance" : "Insurance", at: $2) }, isChanged: { $0.title == "Car insurance" }),
        item("a day", { $0.setDay($1 ? LocalDate(2026, 10, 23) : nil, for: .due, at: $2) }, isChanged: { $0.dueDate != nil }),
        item(
            "project", { $0.setProject($1 ? $0.modelContext?.insertProject("Kitchen") : nil, at: $2) },
            isChanged: { $0.project?.title == "Kitchen" }),
        item(
            "area",
            { item, changes, now in
                let home = changes ? Area(name: "Home") : nil
                home.map { item.modelContext?.insert($0) }
                item.setArea(home, at: now)
            }, isChanged: { $0.area?.name == "Home" }),
        item("waiting for", { $0.setWaitingFor($1 ? "Sam" : "  ", at: $2) }, isChanged: { $0.waitingOn == "Sam" }),
        item("time estimate", { $0.setTimeEstimate($1 ? .fifteenMinutes : nil, at: $2) }, isChanged: { $0.timeEstimate == .fifteenMinutes }),
        item("energy", { $0.setEnergy($1 ? .medium : nil, at: $2) }, isChanged: { $0.energy == .medium }),
        item("done", { $1 ? $0.markDone(at: $2) : $0.reopen(at: $2) }, isChanged: { $0.status == .done && $0.completedAt != nil }),
        Setter(testDescription: "done again") { context in
            let item = Item(title: "Insurance", list: .action)
            context.insert(item)
            item.markDone(at: .distantPast)
            return (
                { $0 ? item.reopen(at: $1) : item.markDone(at: $1) }, { item.status == .open || item.completedAt != .distantPast },
                { item.modifiedAt }
            )
        },
        Setter(testDescription: "an area's name") { context in
            let area = Area(name: "Home")
            context.insert(area)
            area.modifiedAt = .distantPast
            return ({ area.setName($0 ? "House" : "Home", at: $1) }, { area.name == "House" }, { area.modifiedAt })
        },
        Setter(testDescription: "a context's name") { context in
            let calls = try context.context(named: "Calls")
            calls.modifiedAt = .distantPast
            return ({ calls.setName($0 ? "Phone" : "Calls", at: $1) }, { calls.name == "Phone" }, { calls.modifiedAt })
        },
        Setter(testDescription: "hiding a context") { context in
            let calls = try context.context(named: "Calls")
            calls.modifiedAt = .distantPast
            return ({ calls.setHidden($0, at: $1) }, { calls.isHidden }, { calls.modifiedAt })
        },
    ]
}

@MainActor
struct NewRecordTests {
    static let now = Date(timeIntervalSince1970: 2_000_000)
    let context: ModelContext

    init() throws {
        context = try .inMemory(seeded: true)
    }

    @Test func eachIsMadeTrimmedAndPutLast() throws {
        let area = try #require(NewRecord.area(named: " Garden ", in: context))
        let later = try #require(NewRecord.area(named: "Travel", in: context))
        #expect(area.name == "Garden" && later.sortOrder == area.sortOrder + 1)
        let made = try #require(NewRecord.context(named: "Online", in: context))
        #expect(made.sortOrder == Double(Context.builtIn.count) && !made.isBuiltIn)
    }

    @Test func anItemIsMadeEmptyWhereItsAsked() throws {
        let area = try #require(NewRecord.area(named: "Work", in: context))
        let item = NewRecord.item(in: .action, scheduled: LocalDate(2026, 10, 23), area: area.id, in: context)
        #expect(item.title.isEmpty && item.bucket == .action && item.area === area)
        #expect(item.day(.scheduled) == LocalDate(2026, 10, 23))
        #expect(NewRecord.item(in: .inbox, in: context).area == nil)
    }

    @Test func aBlankNameOrNoItemsMakeNothing() throws {
        let item = Item(title: "Fix the gate", list: .action)
        context.insert(item)
        #expect(NewRecord.area(named: "  ", in: context) == nil)
        #expect(NewRecord.context(named: "", in: context) == nil)
        #expect(NewRecord.area(named: " ", for: [item], in: context) == nil)
        #expect(NewRecord.context(named: " ", for: [item], in: context) == nil)
        #expect(NewRecord.area(named: "Work", for: [], in: context) == nil)
        #expect(try context.fetchCount(FetchDescriptor<Area>()) == 0 && item.area == nil)
    }

    @Test func aNewAreaGoesToEveryItemAndUndoingDeletesIt() throws {
        let home = Area(name: "Home")
        context.insert(home)
        let items = ["Fix the gate", "Paint the fence"].map { title in
            let item = Item(title: title, list: .action)
            context.insert(item)
            return item
        }
        items[0].area = home
        try context.save()
        let undo = try #require(NewRecord.area(named: "  Garden ", for: items, in: context, at: Self.now))
        try context.save()
        let garden = try #require(try context.fetch(FetchDescriptor<Area>()).first { $0.name == "Garden" })
        #expect(garden.sortOrder > home.sortOrder)
        #expect(items.allSatisfy { $0.area?.id == garden.id && $0.modifiedAt == Self.now })
        Clarifier.undo(undo, in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Area>()).map(\.name) == ["Home"])
        #expect(items[0].area?.id == home.id && items[1].area == nil)
    }

    @Test func aNameAlreadyThereUsesThatOneAndUndoKeepsIt() throws {
        let home = Area(name: "Home")
        context.insert(home)
        let item = Item(title: "Fix the gate", list: .action)
        context.insert(item)
        try context.save()
        let undo = try #require(NewRecord.area(named: "home", for: [item], in: context))
        #expect(item.area?.id == home.id)
        Clarifier.undo(undo, in: context)
        #expect(try context.fetchCount(FetchDescriptor<Area>()) == 1 && item.area == nil)
    }

    @Test func aNewContextGoesToEveryItemAndUndoingDeletesIt() throws {
        let items = ["Plant bulbs", "Water the beds"].map { title in
            let item = Item(title: title, list: .action)
            context.insert(item)
            return item
        }
        try context.save()
        let count = try context.fetchCount(FetchDescriptor<Context>())
        let undo = try #require(NewRecord.context(named: "Garden", for: items, in: context, at: Self.now))
        try context.save()
        #expect(items.allSatisfy { $0.contexts?.map(\.name) == ["Garden"] && $0.modifiedAt == Self.now })
        #expect(try context.fetchCount(FetchDescriptor<Context>()) == count + 1)
        Clarifier.undo(undo, in: context)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Context>()) == count)
        #expect(items.allSatisfy { ($0.contexts ?? []).isEmpty })
    }

    @Test func aHiddenContextByThatNameIsShownAndUndoHidesItAgain() throws {
        let calls = try context.context(named: "Calls")
        calls.isHidden = true
        let item = Item(title: "Call the plumber", list: .action)
        context.insert(item)
        try context.save()
        let undo = try #require(NewRecord.context(named: "calls", for: [item], in: context))
        #expect(!calls.isHidden && item.contexts?.map(\.id) == [calls.id])
        Clarifier.undo(undo, in: context)
        #expect(calls.isHidden && (item.contexts ?? []).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Context>()).contains { $0.id == calls.id })
    }
}
