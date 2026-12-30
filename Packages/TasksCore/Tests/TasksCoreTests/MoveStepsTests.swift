import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct MoveStepsTests {
    let today = OverviewTests.today
    let doneSince = OverviewTests.doneSince

    /// Every place a move can name.
    nonisolated static let places: [MovePlace] =
        Bucket.allCases.map(MovePlace.list) + [.today, .day(friday)] + OverviewColumn.allCases.map(MovePlace.column)
    /// Three days after today.
    nonisolated static let friday = LocalDate(2026, 11, 13)

    func steps(_ state: BoardItem, to place: MovePlace) throws -> [MoveStep]? {
        MoveSteps.steps(for: state.make(in: try .inMemory(seeded: true)), to: place, today: today, doneSince: doneSince)
    }

    @Test(arguments: [
        (BoardItem.action, MovePlace.list(.action), [MoveStep]?.some([])),
        (.inbox, .list(.action), [.move(.action)]),
        (.waiting, .list(.action), [.move(.action)]),
        (.someday, .list(.action), [.move(.action)]),
        (.noteWithSubNotes, .list(.action), [.move(.action)]),
        (.inbox, .list(.inbox), []),
        (.action, .list(.inbox), [.move(.inbox)]),
        (.waiting, .list(.inbox), [.move(.inbox)]),
        (.noteWithSubNotes, .list(.inbox), [.move(.inbox)]),
        (.actionDoneToday, .list(.inbox), [.move(.inbox)]),
        (.trashed, .list(.inbox), nil),
        (.action, .list(.waiting), [.waitFor]),
        (.noteWithSubNotes, .list(.waiting), [.waitFor]),
        (.noteWithSubNotes, .list(.someday), [.move(.someday)]),
        (.action, .list(.trash), [.trash]),
        (.trashed, .list(.trash), []),
        (.trashed, .list(.action), nil),
        (.actionDoneToday, .list(.someday), [.move(.someday)]),
    ])
    func aMoveToAListMakesTheListsOwnMove(_ state: BoardItem, _ place: MovePlace, _ expected: [MoveStep]?) throws {
        #expect(try steps(state, to: place) == expected)
    }

    @Test(arguments: [
        (BoardItem.action, [MoveStep]?.some([.schedule(OverviewTests.today)])),
        (.actionScheduledToday, []),
        (.actionScheduledLater, [.schedule(OverviewTests.today)]),
        (.actionDueToday, [.schedule(OverviewTests.today)]),
        (.inbox, [.schedule(OverviewTests.today)]),
        (.waiting, [.move(.action), .schedule(OverviewTests.today)]),
        (.someday, [.move(.action), .schedule(OverviewTests.today)]),
        (.note, [.move(.action), .schedule(OverviewTests.today)]),
        (.actionDoneToday, [.reopen, .schedule(OverviewTests.today)]),
        (.noteWithSubNotes, [.move(.action), .schedule(OverviewTests.today)]),
        (.trashed, nil),
        (.dropped, nil),
    ])
    func schedulingForTodayPutsItOnTodayAsSomethingToDo(_ state: BoardItem, _ expected: [MoveStep]?) throws {
        #expect(try steps(state, to: .today) == expected)
    }

    @Test(arguments: [
        (BoardItem.action, [MoveStep]?.some([.schedule(friday)])),
        (.actionScheduledToday, [.schedule(friday)]),
        (.inbox, [.schedule(friday)]),
        (.waiting, [.move(.action), .schedule(friday)]),
        (.someday, [.move(.action), .schedule(friday)]),
        (.note, [.move(.action), .schedule(friday)]),
        (.actionDoneToday, [.reopen, .schedule(friday)]),
        (.trashed, nil),
    ])
    func anotherDayTakesWhatTodayTakes(_ state: BoardItem, _ expected: [MoveStep]?) throws {
        #expect(try steps(state, to: .day(Self.friday)) == expected)
    }

    @Test(arguments: [
        (BoardItem.inbox, OverviewColumn.inbox, [MoveStep]?.some([])),
        (.action, .inbox, [.move(.inbox)]),
        (.waiting, .inbox, [.move(.inbox)]),
        (.actionDoneToday, .inbox, [.reopen, .move(.inbox)]),
        (.inboxDoneToday, .inbox, [.reopen]),
        (.actionScheduledToday, .actions, [.unschedule]),
        (.actionScheduledEarlier, .actions, [.unschedule]),
        (.actionScheduledLater, .actions, []),
        (.actionDueToday, .actions, nil),
        (.waiting, .actions, [.move(.action)]),
        (.inbox, .actions, [.move(.action)]),
        (.actionDoneToday, .actions, [.reopen]),
        (.waiting, .today, [.move(.action), .schedule(OverviewTests.today)]),
        (.actionScheduledLater, .today, [.schedule(OverviewTests.today)]),
        (.inboxDueToday, .today, [.schedule(OverviewTests.today)]),
        (.waitingDoneToday, .today, [.reopen, .move(.action), .schedule(OverviewTests.today)]),
        (.inbox, .doneToday, [.markDone]),
        (.waiting, .doneToday, [.markDone]),
        (.note, .doneToday, nil),
        (.actionDoneYesterday, .doneToday, nil),
        (.inbox, .waiting, [.waitFor]),
        (.actionDoneToday, .waiting, [.reopen, .waitFor]),
        (.waitingDoneToday, .waiting, [.reopen, .waitFor]),
    ])
    func aMoveToAColumnMakesTheChangesThatPutItThere(_ state: BoardItem, _ column: OverviewColumn, _ expected: [MoveStep]?) throws {
        #expect(try steps(state, to: .column(column)) == expected)
    }

    /// Whether `item` is in `place`, as a move there would leave it.
    func isIn(_ item: Item, _ place: MovePlace) -> Bool {
        switch place {
        case .list(let bucket): item.list == bucket
        case .today: item.status == .open && item.list == .action && item.day(.scheduled) == today
        case .day(let day): item.status == .open && item.list == .action && item.day(.scheduled) == day
        case .column(let column): Overview.column(of: item, today: today, doneSince: doneSince, showsHidden: true) == column
        }
    }

    @Test(arguments: BoardItem.allCases, places)
    func everyMoveItOffersPutsTheItemThere(_ state: BoardItem, _ place: MovePlace) throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = state.make(in: context)
        guard let steps = MoveSteps.steps(for: item, to: place, today: today, doneSince: doneSince) else { return }
        #expect(steps.isEmpty == isIn(item, place), "none when it's there already")
        _ = MoveSteps.make(steps, to: item, today: today, waitingFor: "Sam", calendar: OverviewTests.calendar, at: doneSince.addingTimeInterval(7200))
        #expect(isIn(item, place))
    }

    @Test func eachStepsUndoPutsTheItemBack() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = BoardItem.waiting.make(in: context)
        try context.save()
        let steps = try #require(MoveSteps.steps(for: item, to: .today, today: today, doneSince: doneSince))
        let made = MoveSteps.make(steps, to: item, today: today, calendar: OverviewTests.calendar)
        try context.save()
        #expect(isIn(item, .today) && !made.reopened)
        for undo in made.undos.reversed() { #expect(Clarifier.undo(undo, in: context)) }
        #expect(item.waitingOn == "Priya" && item.scheduledDate == nil)
    }

    @Test func anItemPutBackInTheInboxKeepsItsDetailsAndTheDayItCameIn() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = BoardItem.waitingDueToday.make(in: context)
        let calls = try #require(try context.fetch(FetchDescriptor<Context>()).first)
        item.contexts = [calls]
        try context.save()
        let captured = item.createdAt
        let steps = try #require(MoveSteps.steps(for: item, to: .list(.inbox), today: today, doneSince: doneSince))
        let made = MoveSteps.make(steps, to: item, today: today)
        try context.save()
        #expect(item.list == .inbox && item.createdAt == captured)
        #expect(item.waitingOn == "Priya" && item.day(.due) == today && item.contexts?.map(\.id) == [calls.id])
        for undo in made.undos.reversed() { #expect(Clarifier.undo(undo, in: context)) }
        #expect(item.list == .waiting)
    }

    @Test func anItemPutBackInTheInboxFromWaitingIsScheduledForTodayAsAnAction() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = BoardItem.waitingDueToday.make(in: context)
        _ = MoveSteps.make([.move(.inbox)], to: item, today: today)
        let steps = try #require(MoveSteps.steps(for: item, to: .today, today: today, doneSince: doneSince))
        let made = MoveSteps.make(steps, to: item, today: today)
        #expect(item.list == .action && item.day(.scheduled) == today && item.waitingFor == nil)
        #expect(Overview.column(of: item, today: today, doneSince: doneSince) == .today)
        for undo in made.undos.reversed() { #expect(Clarifier.undo(undo, in: context)) }
        #expect(item.list == .inbox && item.waitingOn == "Priya")
    }

    @Test func movingToWaitingAsksForSomeoneOnlyWhenItHasNoOne() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let item = BoardItem.waitingDoneToday.make(in: context)
        let steps = try #require(MoveSteps.steps(for: item, to: .column(.waiting), today: today, doneSince: doneSince))
        let made = MoveSteps.make(steps, to: item, today: today, waitingFor: "Sam")
        #expect(item.waitingOn == "Priya" && made.reopened)
    }
}
