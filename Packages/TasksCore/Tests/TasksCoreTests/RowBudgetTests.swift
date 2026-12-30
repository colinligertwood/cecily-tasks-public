import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Which of a row's details a list with a budget shows.
@MainActor
struct RowBudgetTests {
    let context: ModelContext
    let today = LocalDate(2026, 11, 6)

    init() throws {
        context = try .inMemory()
    }

    func item(_ title: String, _ bucket: Bucket = .action) -> Item {
        let item = Item(title: title, bucket: bucket)
        context.insert(item)
        return item
    }

    func row(_ item: Item, _ budget: RowBudget?) -> RowValue {
        RowValue(ItemDetails(item: item, today: today), showsHidden: false, narrowedToArea: false).onRow(budget)
    }

    /// The fields on the line under the row's title.
    func shown(_ item: Item, _ budget: RowBudget?) -> [ItemField] {
        row(item, budget).details.map(\.field)
    }

    @Test func aListShowsTheDetailsItNamesInItsOrder() {
        let call = item("Call the builder")
        call.setEnergy(.low)
        call.setTimeEstimate(.fifteenMinutes)
        call.setDay(today.adding(days: 3), for: .due)
        #expect(shown(call, RowBudget([.timeEstimate, .due])) == [.timeEstimate, .due])
    }

    @Test func aListShowsNoMoreThanItsLimit() {
        let call = item("Call the builder")
        call.setEnergy(.low)
        call.setTimeEstimate(.fifteenMinutes)
        call.setDay(today.adding(days: 3), for: .due)
        #expect(shown(call, RowBudget([.due, .timeEstimate, .energy], limit: 2)) == [.due, .timeEstimate])
    }

    @Test func aFieldThatIsntSetLeavesRoomForTheNext() {
        let call = item("Call the builder")
        call.setEnergy(.low)
        #expect(shown(call, RowBudget([.due, .timeEstimate, .energy])) == [.energy])
    }

    @Test func aScheduledDayThatHasPassedComesStraightAfterTheDueDate() {
        let call = item("Call the builder")
        call.setTimeEstimate(.fifteenMinutes)
        call.setEnergy(.low)
        call.setDay(today.adding(days: 2), for: .due)
        call.setDay(today.adding(days: -1), for: .scheduled)
        #expect(shown(call, .toPlan) == [.due, .scheduled, .timeEstimate])
        #expect(shown(call, RowBudget([.timeEstimate, .energy])) == [.timeEstimate, .energy], "without due dates, it isn't shown")
    }

    @Test func aScheduledDayToComeKeepsItsPlace() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: 2), for: .due)
        call.setDay(today.adding(days: 1), for: .scheduled)
        call.setDay(today.adding(days: 3), for: .followUp)
        #expect(shown(call, .planned) == [.due, .scheduled, .followUp])
        #expect(shown(call, .toPlan) == [.due])
    }

    @Test func aListLeavesOutWhatItSaysAlready() {
        let call = item("Call the builder")
        call.setDay(today, for: .scheduled)
        call.setDay(today.adding(days: 3), for: .followUp)
        #expect(shown(call, .planned.leaving(.scheduled)) == [.followUp])
    }

    @Test func aDayThatHasPassedShowsWhereItsLeftOut() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: -2), for: .due)
        call.setDay(today.adding(days: -1), for: .scheduled)
        let shown = row(call, .planned.leaving(.due, .scheduled))
        #expect(shown.beforeTitle.map(\.field) == [.due] && shown.details.map(\.field) == [.scheduled])
    }

    @Test func anOverdueDateGoesBeforeTheTitleAndWhoItsForAfterIt() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: -2), for: .due)
        call.setWaitingFor("Sam")
        call.setPromisedTo(["Alex"])
        call.setDay(today.adding(days: 3), for: .followUp)
        let shown = row(call, .planned)
        #expect(shown.beforeTitle.map(\.field) == [.due])
        #expect(shown.afterTitle.map(\.field) == [.promisedTo])
        #expect(shown.afterTitle.flatMap(\.tags).map(\.text) == ["for Alex"])
        #expect(shown.details.map(\.field) == [.waitingFor, .followUp], "who it's waiting for stays a detail")
    }

    @Test func aDueDateOfTodayGoesBeforeTheTitle() {
        let call = item("Call the builder")
        call.setDay(today, for: .due)
        let shown = row(call, .planned)
        #expect(shown.beforeTitle.map(\.field) == [.due] && shown.details.isEmpty)
        #expect(shown.beforeTitle.flatMap(\.tags).allSatisfy { $0.isDueToday && !$0.isOverdue })
    }

    @Test func aDateToComeStaysUnderTheTitle() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: 2), for: .due)
        let shown = row(call, .planned)
        #expect(shown.beforeTitle.isEmpty && shown.details.map(\.field) == [.due])
    }

    @Test func aPersonTheListSaysAlreadyIsLeftOut() {
        let call = item("Call the builder")
        call.setWaitingFor("Sam")
        call.setPromisedTo(["Alex"])
        #expect(row(call, .planned.leaving(.promisedTo)).afterTitle.isEmpty)
        #expect(!shown(call, .planned.leaving(.waitingFor)).contains(.waitingFor))
        #expect(row(call, .reference).afterTitle.isEmpty, "reference shows no people")
    }

    @Test func peopleDontCountTowardTheLine() {
        let call = item("Call the builder")
        call.setPromisedTo(["Alex"])
        call.setDay(today.adding(days: 2), for: .due)
        call.setTimeEstimate(.fifteenMinutes)
        call.setEnergy(.low)
        #expect(shown(call, .toPlan) == [.due, .timeEstimate, .energy])
    }

    @Test(arguments: [(Bucket.inbox, RowBudget.toPlan), (.action, .toPlan), (.someday, .toPlan), (.reference, .reference)])
    func searchAndTheTrashShowEachItemAsItsListDoes(bucket: Bucket, budget: RowBudget) {
        let thing = item("Thing", bucket)
        #expect(RowBudgets.byList.budget(for: thing) == budget)
        thing.trashedAt = .now
        #expect(RowBudgets.byList.budget(for: thing) == budget, "in the trash, by the list it came from")
    }

    @Test func anItemWaitingOnSomeoneIsPlanned() {
        let call = item("Call the builder")
        call.setWaitingFor("Sam")
        #expect(RowBudgets.byList.budget(for: call) == .planned)
    }

    @Test func withoutABudgetARowShowsEverything() {
        let call = item("Call the builder")
        call.setEnergy(.low)
        call.setTimeEstimate(.fifteenMinutes)
        #expect(shown(call, nil) == [.timeEstimate, .energy])
    }

    @Test func arrangingARowAgainChangesNothing() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: -2), for: .due)
        call.setPromisedTo(["Alex"])
        #expect(row(call, .planned).onRow(.planned) == row(call, .planned))
    }

    @Test(arguments: [RowBudget.planned, .toPlan, .reference])
    func everyListShowsTheTaskARowIsUnder(_ budget: RowBudget) {
        let task = item("Renovate the kitchen")
        let step = item("Call the builder")
        step.parent = task
        step.setEnergy(.low)
        step.setTimeEstimate(.fifteenMinutes)
        step.setDay(today.adding(days: 3), for: .due)
        step.setPromisedTo(["Alex"])
        #expect(shown(step, budget).last == .project)
        #expect(shown(step, budget).count { $0 != .project } <= budget.limit)
    }
}
