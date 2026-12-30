import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct ActionsListTests {
    static let today = LocalDate(2026, 10, 21)
    static let start = Date(timeIntervalSince1970: 1_000_000)
    let context: ModelContext
    let calls: Context
    let errands: Context

    init() throws {
        context = try .inMemory()
        calls = Context(name: "Calls")
        calls.sortOrder = 1
        errands = Context(name: "Errands")
        errands.sortOrder = 0
        context.insert(calls)
        context.insert(errands)
    }

    /// An action made `minute` minutes after the start, so later ones are newer.
    func action(_ title: String, minute: Double, _ contexts: [Context] = []) -> Item {
        let item = Item(title: title, list: .action)
        item.createdAt = Self.start.addingTimeInterval(minute * 60)
        context.insert(item)
        item.contexts = contexts
        return item
    }

    func titles(_ groups: [ListGroup]) -> [[String]] {
        groups.map { $0.items.map(\.title) }
    }

    func groups(_ items: [Item], by grouping: ActionsGrouping, _ filter: ActionsFilter = ActionsFilter()) -> [ListGroup] {
        ActionsList.groups(items, by: grouping, filter: filter, today: Self.today, doneSince: nil)
    }

    // MARK: Grouping

    @Test func aContextFilterAdmitsOnlyActionsInThatContext() {
        let ring = action("Ring the vet", minute: 0, [calls])
        let post = action("Post the parcel", minute: 1, [errands])
        let read = action("Read the lease", minute: 2)
        let filter = ActionsFilter(context: calls.id)
        #expect([ring, post, read].filter { filter.admits($0, today: Self.today) } == [ring])
        #expect(!filter.isEmpty && ActionsFilter().isEmpty)
    }

    @Test func aWordsFilterAdmitsOnlyItemsWithEveryWord() {
        let ring = action("Ring the vet", minute: 0)
        let post = action("Post the parcel", minute: 1)
        post.body = "Ask the vet for a box"
        let read = action("Read the lease", minute: 2)
        let filter = ActionsFilter(words: "VET")
        #expect([ring, post, read].filter { filter.admits($0, today: Self.today) } == [ring, post])
        #expect(ActionsFilter(words: "vet box").admits(post, today: Self.today) && !ActionsFilter(words: "vet box").admits(ring, today: Self.today))
        #expect(!filter.isEmpty && ActionsFilter(words: "  ").isEmpty)
    }

    @Test func aNewActionStartsWithWhatTheFilterNarrowsTo() {
        let defaults = ActionsFilter(time: .fifteenMinutes, energy: .low, dueSoon: true, context: calls.id).defaults(in: .action)
        #expect(defaults.bucket == .chosen(.action) && defaults.contexts == .chosen([calls.id]))
        #expect(defaults.timeEstimate == .chosen(.fifteenMinutes) && defaults.energy == .chosen(.low) && defaults.due == .unchosen)
        #expect(ActionsFilter().defaults(in: .action) == .list(.action))
    }

    @Test func byPersonGroupsEachPersonsActionsInNameOrderWithTheRestLast() {
        let report = action("Send the report", minute: 1)
        report.promisedTo = ["Sam"]
        let slides = action("Share the slides", minute: 2)
        slides.promisedTo = ["sam", "Alex"]
        let quote = action("Get the quote", minute: 3)
        quote.promisedTo = ["Alex"]
        let alone = action("Water the plants", minute: 4)
        let found = groups([report, slides, quote, alone], by: .person)
        #expect(titles(found) == [["Get the quote", "Share the slides"], ["Share the slides", "Send the report"], ["Water the plants"]])
        if case .noPerson = found.last?.heading {} else { Issue.record("the rest are last, for no one") }
    }

    @Test func byContextInTheContextsOrderWithAnywhereLast() {
        let online = Context(name: "Online")
        online.isHidden = true
        context.insert(online)
        let items = [
            action("Call the bank", minute: 1, [calls]),
            action("Buy stamps", minute: 2, [errands]),
            action("Read the lease", minute: 3),
            action("Call Sam", minute: 4, [calls]),
            action("Return the parcel", minute: 5, [calls, errands]),
            action("Renew the domain", minute: 6, [online]),
        ]
        let groups = groups(items, by: .context)
        #expect(groups.map(\.id) == ["context-\(errands.id)", "context-\(calls.id)", "no-context"], "a hidden context has no group")
        #expect(
            titles(groups) == [
                ["Return the parcel", "Buy stamps"], ["Return the parcel", "Call Sam", "Call the bank"], ["Renew the domain", "Read the lease"],
            ], "an action with several contexts is in each")
    }

    @Test func byProjectInTheProjectsOrder() {
        let garden = context.insertProject("Garden")
        garden.sortOrder = 2
        let taxes = context.insertProject("Taxes")
        taxes.sortOrder = 1
        let seeds = action("Buy seeds", minute: 1)
        seeds.parent = garden
        let receipts = action("Gather receipts", minute: 2)
        receipts.parent = taxes
        let loose = action("Call the bank", minute: 3)
        let groups = groups([garden, taxes, seeds, receipts, loose], by: .project)
        #expect(groups.map(\.id) == ["project-\(taxes.id)", "project-\(garden.id)", "no-project"])
        #expect(titles(groups) == [["Taxes"], ["Garden"], ["Call the bank"]], "each task with subtasks heads its own group")
    }

    @Test func byAreaUsesTheTasksOwnArea() {
        let home = Area(name: "Home")
        let work = Area(name: "Work")
        work.sortOrder = 1
        let garden = context.insertProject("Garden")
        for model in [home, work] { context.insert(model) }
        garden.area = home
        let seeds = action("Buy seeds", minute: 1)
        seeds.parent = garden
        let report = action("Write the report", minute: 2)
        report.area = work
        let loose = action("Call the bank", minute: 3)
        let groups = groups([garden, seeds, report, loose], by: .area)
        #expect(groups.map(\.id) == ["area-\(home.id)", "area-\(work.id)", "no-area"])
        #expect(titles(groups) == [["Garden"], ["Write the report"], ["Call the bank"]])
    }

    @Test func ungroupedIsOneGroupNewestFirst() {
        let items = [action("Older", minute: 1, [calls]), action("Newer", minute: 2)]
        #expect(titles(groups(items, by: .none)) == [["Newer", "Older"]])
        #expect(groups([], by: .none).isEmpty)
    }

    @Test(arguments: ActionsGrouping.allCases)
    func everyActionButSubtasksIsGrouped(grouping: ActionsGrouping) {
        let open = action("Open", minute: 1)
        let waiting = action("Waiting", minute: 2)
        waiting.waitingOn = "Sam"
        let later = action("Later", minute: 3)
        later.scheduledDate = Self.today.adding(days: 1).storedDate
        let sub = action("Subtask", minute: 4)
        sub.parent = open
        let alone = action("Alone", minute: 5)
        #expect(
            groups([open, waiting, later, sub, alone], by: grouping).flatMap(\.items).map(\.title).sorted() == ["Alone", "Later", "Open", "Waiting"])
    }

    @Test func doneTodayStaysInItsGroup() {
        let dayStart = Self.start
        let done = action("Call the bank", minute: 1, [calls])
        done.markDone(at: dayStart.addingTimeInterval(120))
        let groups = ActionsList.groups([done], by: .context, today: Self.today, doneSince: dayStart)
        #expect(titles(groups) == [["Call the bank"]])
    }

    @Test func aTaskStaysInItsGroupAfterGettingASubtask() {
        let task = action("Paint the shed", minute: 1, [calls])
        let moved = action("Buy brushes", minute: 2, [errands])
        moved.parent = task
        #expect(titles(groups([task, moved], by: .context)) == [["Paint the shed"]], "groups are of tasks; its subtask is under it")
    }

    @Test func aFilterWithSubtasksShowsATaskForTheSubtaskItAdmits() {
        let task = action("Paint the shed", minute: 1)
        let quick = action("Buy brushes", minute: 2)
        quick.parent = task
        quick.timeEstimate = .fiveMinutes
        let slow = action("Sand the walls", minute: 3)
        slow.parent = task
        slow.timeEstimate = .twoHoursOrMore
        let filter = ActionsFilter(time: .fiveMinutes)
        #expect(groups([task, quick, slow], by: .none, filter).isEmpty, "without subtasks, the task's own details")
        let shown = ActionsList.groups([task, quick, slow], by: .none, filter: filter, today: Self.today, doneSince: nil, withSubtasks: true)
        #expect(titles(shown) == [["Paint the shed"]])
        let rows = ListRow.rows(
            shown[0].items, subtasks: filter.subtaskRows(nests: true, today: Self.today, doneSince: .distantPast, showsHidden: false))
        #expect(rows.map(\.item.title) == ["Paint the shed", "Buy brushes"])
        #expect(rows.map(\.isDimmed) == [true, false], "the task is dimmed, not matching itself")
    }

    @Test func anyListNarrowsByTheFilterTheWayActionsDoes() {
        let task = action("Paint the shed", minute: 1)
        let quick = action("Buy brushes", minute: 2)
        quick.parent = task
        quick.timeEstimate = .fiveMinutes
        let slow = action("Sand the walls", minute: 3)
        slow.parent = task
        slow.timeEstimate = .twoHoursOrMore
        let other = action("Call the plumber", minute: 4)
        let filter = ActionsFilter(time: .fiveMinutes)
        let nested = SubtaskRows(nests: true, standsAlone: false, today: Self.today, doneSince: .distantPast)
        let rows = ListRow.rows([task, other], subtasks: nested, filter: filter)
        #expect(rows.map(\.item.title) == ["Paint the shed", "Buy brushes"], "a task stays for a subtask the filter admits")
        #expect(rows.map(\.isDimmed) == [true, false])
        let unnested = SubtaskRows(nests: false, standsAlone: false, today: Self.today, doneSince: .distantPast)
        #expect(ListRow.rows([task, other], subtasks: unnested, filter: filter).isEmpty, "without subtasks, the task's own details")
        #expect(ListRow.rows([task, other], subtasks: nested, filter: ActionsFilter()).map(\.item.title).count == 4, "no filter, every row")
    }

    // MARK: Filters

    @Test(arguments: [
        (TimeEstimate.fiveMinutes, ["5"]),
        (.thirtyMinutes, ["5", "30"]),
        (.twoHoursOrMore, ["5", "30", "2h"]),
    ])
    func timeShowsWhatFits(time: TimeEstimate, shown: [String]) {
        let items = [(TimeEstimate.fiveMinutes, "5"), (.thirtyMinutes, "30"), (.twoHoursOrMore, "2h")].enumerated().map { index, pair in
            let item = action(pair.1, minute: -Double(index))
            item.timeEstimate = pair.0
            return item
        }
        let unknown = action("unknown", minute: -10)
        #expect(groups(items + [unknown], by: .none, ActionsFilter(time: time)).flatMap(\.items).map(\.title) == shown)
    }

    @Test(arguments: [(Energy.low, ["low"]), (.medium, ["low", "medium"]), (.high, ["low", "medium", "high"])])
    func energyShowsWhatMatches(energy: Energy, shown: [String]) {
        let items = Energy.allCases.enumerated().map { index, needed in
            let item = action(needed.rawValue, minute: -Double(index))
            item.energy = needed
            return item
        }
        let unknown = action("unknown", minute: -10)
        #expect(groups(items + [unknown], by: .none, ActionsFilter(energy: energy)).flatMap(\.items).map(\.title) == shown)
    }

    @Test(arguments: [(-3, true), (0, true), (7, true), (8, false)])
    func dueSoonIsWithinAWeek(daysAhead: Int, isShown: Bool) {
        let item = action("Renew the passport", minute: 1)
        item.dueDate = Self.today.adding(days: daysAhead).storedDate
        let undated = action("Undated", minute: 2)
        let shown = groups([item, undated], by: .none, ActionsFilter(dueSoon: true)).flatMap(\.items).map(\.title)
        #expect(shown == (isShown ? ["Renew the passport"] : []))
    }

    @Test func filtersCombine() {
        let quick = action("Quick and easy", minute: 1)
        quick.timeEstimate = .fiveMinutes
        quick.energy = .low
        let hard = action("Quick but hard", minute: 2)
        hard.timeEstimate = .fiveMinutes
        hard.energy = .high
        let filter = ActionsFilter(time: .fifteenMinutes, energy: .low)
        #expect(!filter.isEmpty && ActionsFilter().isEmpty)
        #expect(groups([quick, hard], by: .none, filter).flatMap(\.items).map(\.title) == ["Quick and easy"])
    }
}
