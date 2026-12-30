import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct ListRulesTests {
    static let today = LocalDate(2026, 10, 21)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    /// Where a project is: active, on Someday, done, dropped or in the trash.
    enum ProjectState: CaseIterable, Sendable {
        case active, someday, done, dropped, trash
    }

    func project(_ title: String, _ state: ProjectState = .active) -> Item {
        let project = Item(title: title, list: .action)
        switch state {
        case .active: break
        case .someday: project.bucket = .someday
        case .done: project.status = .done
        case .dropped: project.status = .dropped
        case .trash: project.trashedAt = .now
        }
        context.insert(project)
        return project
    }

    /// An item in a stalled-detection case: where it is, whether it's open, and the day it's
    /// scheduled for, in days from today.
    struct Piece: Sendable {
        var bucket: Bucket
        var status: ItemStatus = .open
        var scheduledIn: Int?
        var hiddenFor: Int?
        var isSubItem = false
    }

    struct StalledCase: CustomTestStringConvertible, Sendable {
        let label: String
        var status: ProjectState = .active
        let pieces: [Piece]
        let isStalled: Bool
        var testDescription: String { label }
    }

    // Each answer is worked out by hand from the rule for a stalled task.
    @Test(arguments: [
        StalledCase(label: "no subtasks", pieces: [], isStalled: false),
        StalledCase(label: "only done actions", pieces: [Piece(bucket: .action, status: .done)], isStalled: true),
        StalledCase(label: "only dropped actions", pieces: [Piece(bucket: .action, status: .dropped)], isStalled: false),
        StalledCase(label: "an open action", pieces: [Piece(bucket: .action)], isStalled: false),
        StalledCase(label: "only an open waiting item", pieces: [Piece(bucket: .waiting)], isStalled: false),
        StalledCase(label: "only a done waiting item", pieces: [Piece(bucket: .waiting, status: .done)], isStalled: true),
        StalledCase(label: "only someday items", pieces: [Piece(bucket: .someday)], isStalled: true),
        StalledCase(label: "only reference and trash", pieces: [Piece(bucket: .reference), Piece(bucket: .trash)], isStalled: true),
        StalledCase(label: "only an inbox item", pieces: [Piece(bucket: .inbox)], isStalled: true),
        StalledCase(label: "an inbox item scheduled tomorrow", pieces: [Piece(bucket: .inbox, scheduledIn: 1)], isStalled: false),
        StalledCase(label: "an inbox item scheduled today", pieces: [Piece(bucket: .inbox, scheduledIn: 0)], isStalled: true),
        StalledCase(label: "an inbox item scheduled yesterday", pieces: [Piece(bucket: .inbox, scheduledIn: -1)], isStalled: true),
        StalledCase(label: "a done item scheduled tomorrow", pieces: [Piece(bucket: .inbox, status: .done, scheduledIn: 1)], isStalled: true),
        StalledCase(label: "an action scheduled yesterday", pieces: [Piece(bucket: .action, scheduledIn: -1)], isStalled: false),
        StalledCase(label: "a hidden open action", pieces: [Piece(bucket: .action, hiddenFor: 3)], isStalled: false),
        StalledCase(
            label: "an open sub-item under a done action", pieces: [Piece(bucket: .action, status: .done), Piece(bucket: .action, isSubItem: true)],
            isStalled: true),
        StalledCase(
            label: "a done sub-item under a done action",
            pieces: [Piece(bucket: .action, status: .done), Piece(bucket: .action, status: .done, isSubItem: true)], isStalled: true),
        StalledCase(label: "a someday project with no items", status: .someday, pieces: [], isStalled: false),
        StalledCase(label: "a done project with no items", status: .done, pieces: [], isStalled: false),
        StalledCase(label: "a project in the trash with no items", status: .trash, pieces: [], isStalled: false),
        StalledCase(label: "a dropped project with only someday items", status: .dropped, pieces: [Piece(bucket: .someday)], isStalled: false),
    ])
    func stalledFollowsTheRule(_ example: StalledCase) {
        let project = project(example.label, example.status)
        var last: Item?
        for piece in example.pieces {
            let item = Item(title: "Piece", list: piece.bucket)
            item.status = piece.status
            item.scheduledDate = piece.scheduledIn.map { Self.today.adding(days: $0).storedDate }
            item.hideUntil = piece.hiddenFor.map { Self.today.adding(days: $0).storedDate }
            context.insert(item)
            item.parent = piece.isSubItem ? last : project
            last = item
        }
        #expect(project.isStalled(today: Self.today) == example.isStalled)
    }

    @Test(arguments: [(-1, false), (0, false), (1, true), (30, true)])
    func hiddenUntilItsDay(daysAhead: Int, isHidden: Bool) {
        let item = Item(title: "Renew passport", list: .action)
        item.hideUntil = Self.today.adding(days: daysAhead).storedDate
        context.insert(item)
        #expect(item.isHidden(today: Self.today) == isHidden)
        #expect(item.isInActions(today: Self.today) == !isHidden)
    }

    @Test func showingHiddenListsHiddenItemsAndProjects() {
        let project = project("Garden")
        project.hideUntil = Self.today.adding(days: 2).storedDate
        let inProject = Item(title: "Buy seeds", list: .action)
        let waiting = Item(title: "Quote", list: .waiting)
        waiting.hideUntil = Self.today.adding(days: 5).storedDate
        context.insert(inProject)
        context.insert(waiting)
        inProject.parent = project
        #expect(!inProject.isInActions(today: Self.today) && !waiting.isListed(today: Self.today, doneSince: nil))
        #expect(inProject.isInActions(today: Self.today, showsHidden: true))
        #expect(waiting.isListed(today: Self.today, doneSince: nil, showsHidden: true))
    }

    @Test(arguments: [
        (ItemField.due, -1, ItemStatus.open, true), (.due, 0, .open, false), (.due, 1, .open, false),
        (.scheduled, -1, .open, true), (.scheduled, 0, .open, false), (.due, -1, .done, false), (.scheduled, -3, .done, false),
        (.followUp, -1, .open, false), (.hideUntil, -1, .open, false),
    ])
    func aDueOrDoDateThatsPassedIsOverdueWhileOpen(field: ItemField, daysAhead: Int, status: ItemStatus, isOverdue: Bool) {
        let item = Item(title: "Renew passport", list: .action)
        context.insert(item)
        item.setDay(Self.today.adding(days: daysAhead), for: field)
        item.status = status
        #expect(item.isOverdue(field, today: Self.today) == isOverdue)
    }

    @Test func aNoteIsntDoneAndStaysListedWhateverItsStatus() {
        let note = Item(title: "Boiler manual", list: .reference)
        context.insert(note)
        note.status = .done
        note.completedAt = Date(timeIntervalSince1970: 0)
        #expect(!note.takesDone && !note.isDone)
        #expect(note.isListed(today: Self.today, doneSince: Date(timeIntervalSince1970: 1_000_000)))
        let action = Item(title: "Bleed the radiators", list: .action)
        context.insert(action)
        action.markDone(at: Date(timeIntervalSince1970: 0))
        #expect(action.takesDone && action.isDone && !action.isListed(today: Self.today, doneSince: Date(timeIntervalSince1970: 1_000_000)))
    }

    @Test func aHiddenProjectHidesItsItems() {
        let project = project("Garden")
        project.hideUntil = Self.today.adding(days: 2).storedDate
        let item = Item(title: "Buy seeds", list: .action)
        context.insert(item)
        item.parent = project
        #expect(project.isHidden(today: Self.today))
        #expect(item.isHidden(today: Self.today))
        #expect(!item.isInActions(today: Self.today))
        #expect(!item.isHidden(today: Self.today.adding(days: 2)))
        item.hideUntil = Self.today.adding(days: 5).storedDate
        project.hideUntil = nil
        #expect(item.isHidden(today: Self.today), "a subtask has its own Hide Until")
    }

    @Test(arguments: [(-60.0, false), (0, true), (60, true)])
    func aDoneItemStaysUntilTheNextDay(secondsAfterTheDayStarted: Double, isShown: Bool) {
        let dayStart = Date(timeIntervalSince1970: 2_000_000)
        let item = Item(title: "Call the bank", list: .action)
        context.insert(item)
        item.markDone(at: dayStart.addingTimeInterval(secondsAfterTheDayStarted))
        #expect(item.isInActions(today: Self.today, doneSince: dayStart) == isShown)
        #expect(!item.isInActions(today: Self.today), "open only")
    }

    @Test(arguments: [(-1, false, true), (0, false, true), (1, false, false), (nil, true, false)] as [(Int?, Bool, Bool)])
    func anActionIsInActionsWhateverItsDayAndReadyFromItUnlessItsWaiting(daysAhead: Int?, isWaiting: Bool, isReady: Bool) {
        let item = Item(title: "Call the bank", list: isWaiting ? .waiting : .action)
        item.scheduledDate = daysAhead.map { Self.today.adding(days: $0).storedDate }
        context.insert(item)
        #expect(item.list == (isWaiting ? .waiting : .action) && item.isInActions(today: Self.today))
        #expect(item.isReadyAction(today: Self.today) == isReady)
    }

    /// The list, the status, whether it's in Actions, and whether it is when done items are shown.
    @Test(arguments: [
        (Bucket.action, ItemStatus.open, true, true),
        (.action, .done, false, true),
        (.action, .dropped, false, false),
        (.inbox, .open, false, false),
        (.waiting, .open, true, true),
        (.someday, .open, false, false),
        (.reference, .open, false, false),
        (.trash, .open, false, false),
    ])
    func onlyOpenActionsAreInActions(list: Bucket, status: ItemStatus, isInActions: Bool, withDone: Bool) {
        let item = Item(title: "Call the bank", list: list)
        item.status = status
        item.completedAt = status == .open ? nil : .now
        context.insert(item)
        #expect(item.isInActions(today: Self.today) == isInActions)
        #expect(item.isInActions(today: Self.today, doneSince: .distantPast) == withDone)
    }

    @Test(arguments: ProjectState.allCases)
    func onlyActiveProjectsItemsAreInActionsAndListed(state: ProjectState) {
        let project = project("Garden", state)
        let item = Item(title: "Buy seeds", list: .action)
        let waiting = Item(title: "Quote from the plumber", list: .waiting)
        context.insert(item)
        context.insert(waiting)
        item.parent = project
        waiting.parent = project
        #expect(item.isInActions(today: Self.today) == (state == .active))
        #expect(project.isInActions(today: Self.today) == (state == .active), "a task with subtasks is in Actions itself")
        #expect(waiting.isListed(today: Self.today, doneSince: nil) == (state == .active))
    }

    func sequentialProject() -> (Item, [Item]) {
        let project = project("Taxes")
        project.isSequential = true
        let items = ["Gather receipts", "Fill in the form", "Send it"].enumerated().map { index, title in
            let item = Item(title: title, list: .action)
            item.sortOrder = Double(index)
            context.insert(item)
            item.parent = project
            return item
        }
        return (project, items)
    }

    /// The project's rows with its subtasks nested, as whether each is dimmed, the project first.
    func dimmed(_ project: Item, doneSince: Date? = nil) -> [Bool] {
        ListRow.rows([project], subtasks: SubtaskRows(nests: true, standsAlone: false, today: Self.today, doneSince: .distantPast)).map(\.isDimmed)
    }

    @Test func aSequentialProjectDimsAllButItsFirstOpenAction() {
        let (project, items) = sequentialProject()
        #expect(items.allSatisfy { $0.isInActions(today: Self.today) })
        #expect(dimmed(project) == [false, false, true, true])
        items[0].status = .done
        #expect(dimmed(project) == [false, false, false, true], "done, the first stays in place and the next isn't dimmed")
    }

    @Test func aSequentialProjectFollowsItsOrderNotWhenItemsWereMade() {
        let (project, items) = sequentialProject()
        items[2].sortOrder = -1
        let rows = ListRow.rows([project], subtasks: SubtaskRows(nests: true, standsAlone: false, today: Self.today, doneSince: .distantPast))
        #expect(rows.map(\.item.title) == ["Taxes", "Send it", "Gather receipts", "Fill in the form"])
        #expect(rows.map(\.isDimmed) == [false, false, true, true])
    }

    @Test func whatsUnderADimmedSubtaskIsDimmedToo() {
        let (project, items) = sequentialProject()
        let child = Item(title: "Bank statements", list: .action)
        context.insert(child)
        child.parent = items[0]
        let later = Item(title: "Copy the form", list: .action)
        context.insert(later)
        later.parent = items[1]
        #expect(dimmed(project) == [false, false, false, true, true, true])
        #expect(project.openSubtasks.map(\.title) == ["Gather receipts", "Fill in the form", "Send it"])
    }
}
