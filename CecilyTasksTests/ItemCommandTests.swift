import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// The Item menu's commands: when they apply, and moving an item from wherever it is.
@MainActor
struct ItemCommandTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
    }

    /// An item shown in `list`: one in Waiting is in Actions, waiting for Sam.
    func item(_ title: String, _ list: Bucket) -> Item {
        let item = Item(title: title, bucket: list)
        if list == .waiting { item.waitingOn = "Sam" }
        model.context.insert(item)
        model.save()
        return item
    }

    @Test func aNoteIsntDone() {
        let note = item("Boiler manual", .reference)
        let action = item("Bleed the radiators", .action)
        #expect(!model.can(.done, [note]) && model.can(.done, [note, action]))
        model.toggleDone([note, action])
        #expect(note.status == .open && action.status == .done)
        #expect(ItemAction.done.name(for: [note, action]) == "Mark as Not Done")
    }

    @Test func theSelectionTheOpenItemOrItsSelectedSubtasksAreWhatsActedOn() {
        let a = item("A", .inbox)
        let b = item("B", .inbox)
        let subtask = item("Subtask", .action)
        let other = item("Other", .action)
        subtask.parent = b
        other.parent = b
        model.save()
        model.selection = [a.id, b.id]
        #expect(Set(model.commandItems.map(\.id)) == [a.id, b.id])
        model.activeWindow = WindowState(root: .item(b.id))
        #expect(model.commandItems.map(\.id) == [b.id])
        model.openSubtasks = [subtask.id]
        #expect(model.commandItems.map(\.id) == [subtask.id])
        model.openSubtasks = [subtask.id, other.id]
        #expect(Set(model.commandItems.map(\.id)) == [subtask.id, other.id])
        model.openSubtasks = []
        #expect(model.commandItems.map(\.id) == [b.id])
    }

    /// Each case is the list an item starts in, whether it's done first, and the list it's moved to.
    @Test(arguments: [
        (Bucket.inbox, false, Bucket.someday), (.someday, false, .action), (.waiting, false, .action), (.action, true, .reference),
    ])
    func anItemMovedToAnotherListIsThereAndKeepsWhetherItsDone(from: Bucket, done: Bool, to: Bucket) {
        let a = item("A", from)
        if done { model.perform(.done, [a]) }
        model.perform(.move(to), [a])
        #expect(a.list == to && a.bucket == to)
        #expect(a.waitingOn == nil, "nobody is waited for outside Waiting")
        #expect(a.status == (done ? .done : .open))
        #expect(!model.can(.move(to), [a]))
    }

    @Test func aNoteWithSubNotesGoesToAnyListAndIsntDropped() {
        let note = item("Boiler", .reference)
        let page = item("Fault codes", .reference)
        page.parent = note
        for bucket in [Bucket.action, .waiting, .someday, .inbox] { #expect(model.can(.move(bucket), [note]), "\(bucket)") }
        #expect(!model.can(.drop, [note]))
    }

    @Test func trashedItemsKeepTheirListAndCanOnlyBePutBack() {
        let a = item("A", .inbox)
        model.perform(.trash, [a])
        #expect(a.list == .trash && a.bucket == .inbox)
        #expect(!model.can(.done, [a]) && !model.can(.move(.action), [a]) && !model.can(.trash, [a]))
        #expect(model.can(.putBack, [a]))
    }

    /// Each case is the items moved: the list each is in, and who it's already waiting for.
    @Test(arguments: [
        [(Bucket.inbox, String?.none)],
        [(.someday, "Sam"), (.inbox, "Alex")],
        [(.someday, "Sam"), (.inbox, nil)],
    ])
    func movingToWaitingAsksWhoUnlessEveryoneIsNamed(_ cases: [(Bucket, String?)]) {
        let items = cases.enumerated().map { index, start in
            let made = item("Item \(index)", start.0)
            made.waitingOn = start.1
            return made
        }
        let lists = cases.map { $0.0 }
        let everyoneNamed = cases.allSatisfy { $0.1 != nil }
        #expect(ItemAction.move(.waiting).name(for: items) == (everyoneNamed ? "Move to Waiting" : "Move to Waiting…"))
        model.perform(.move(.waiting), items)
        if everyoneNamed {
            #expect(model.askingWaitingFor == nil)
            #expect(items.allSatisfy { $0.list == .waiting } && items.map(\.waitingOn) == cases.map { $0.1 })
            return
        }
        #expect(Set(model.askingWaitingFor?.map(\.id) ?? []) == Set(items.map(\.id)))
        #expect(items.map(\.list) == lists, "nothing moves until a name is given")
        model.moveToWaiting(items, for: "  ")
        #expect(items.map(\.list) == lists && items.map(\.waitingOn) == cases.map { $0.1 }, "a name is needed")
        model.moveToWaiting(items, for: " Alex ")
        #expect(items.allSatisfy { $0.list == .waiting && $0.bucket == .action && $0.waitingOn == "Alex" })
    }

    @Test(arguments: [String?.none, "Sam"])
    func aNewItemInWaitingAsksWhoItsForUnlessItsNamed(name: String?) throws {
        var details = CaptureDetails()
        if let name { details.waitingFor = .chosen(name) }
        #expect(model.add(entry: "Quote", details: details, defaults: .list(.waiting)))
        let made = try #require(try model.context.fetch(FetchDescriptor<Item>()).first { $0.title == "Quote" })
        if name == nil {
            #expect(model.askingWaitingFor?.map(\.id) == [made.id] && made.list == .action)
            model.moveToWaiting([made], for: "Sam")
        } else {
            #expect(model.askingWaitingFor == nil)
        }
        #expect(made.list == .waiting && made.waitingOn == "Sam")
    }

    @Test func aNewPersonIsWhoEveryItemChosenIsWaitingFor() {
        let a = item("Quote", .action)
        let b = item("Keys", .someday)
        model.give(.waitingFor, named: " Alex ", to: [a, b])
        #expect(a.waitingOn == "Alex" && b.waitingOn == "Alex" && a.list == .waiting)
        model.undoManager?.undo()
        #expect(a.waitingOn == nil && b.waitingOn == nil)
    }

    @Test(arguments: [Bucket.action, .waiting, .someday, .reference])
    func aSubtaskMovedToAnotherListStaysUnderItsTask(list: Bucket) {
        let task = item("Kitchen", .action)
        let subtask = item("Worktops", .inbox)
        subtask.waitingOn = "Sam"
        subtask.parent = task
        model.perform(.move(list), [subtask])
        #expect(subtask.list == list && subtask.parent === task)
    }

    @Test(arguments: [
        (Page.overview, false), (.agenda, true), (.waiting, true), (.inbox, true), (.actions, false), (.someday, true), (.reference, true),
        (.trash, true),
    ])
    func theSidebarTakesRowsOnlyWhereTheyCanGo(page: Page, takes: Bool) {
        let a = item("Call the bank", .action)
        #expect(model.drop([ItemsDrag(ids: [a.id])], on: page) == takes)
    }

    @Test func droppingOnTheSidebarMovesTheRows() {
        let a = item("Call the bank", .inbox)
        let b = item("Old offer", .someday)
        model.drop([model.dragged(a)], on: .trash)
        #expect(a.list == .trash && b.list == .someday, "only what's dragged")
        model.drop([ItemsDrag(ids: [b.id])], on: .actions)
        #expect(b.list == .action)
        model.drop([ItemsDrag(ids: [b.id])], on: .waiting)
        #expect(b.list == .action && model.askingWaitingFor?.map(\.id) == [b.id], "asks who it's for")
    }

    @Test func droppingOnAgendaSchedulesForTodayAndTakesItBackFromWaiting() {
        let a = item("Quote for the fence", .waiting)
        model.selection = [a.id]
        #expect(model.drop([model.dragged(a)], on: .agenda))
        #expect(a.list == .action && a.waitingOn == nil && a.day(.scheduled) == model.today)
        #expect(model.takenOut == [a.id] && model.selection == [a.id], "it leaves Waiting, which selects the row after it")
    }

    @Test func droppingOnTheSidebarLeavesTheSelectionToTheList() {
        let a = item("Call the bank", .inbox)
        let b = item("Old offer", .inbox)
        model.selection = [b.id]
        model.drop([ItemsDrag(ids: [a.id])], on: .trash)
        #expect(a.list == .trash && model.selection == [b.id])
    }

    /// Each case is the list an item starts in, and whether it's done first.
    @Test(arguments: [(Bucket.inbox, false), (.waiting, false), (.someday, false), (.reference, false), (.action, true)])
    func scheduleForTodayPutsAnItemOnTodayFromAnyList(from: Bucket, done: Bool) {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        model.undoManager = undoManager
        let a = item("Renew the parking permit", from)
        if done { model.perform(.done, [a]) }
        #expect(model.can(.today, [a]))
        model.perform(.today, [a])
        #expect(a.list == .action && a.status == .open && a.day(.scheduled) == model.today)
        #expect(!model.can(.today, [a]), "scheduled for today already")
        undoManager.undo()
        #expect(a.list == from && a.status == (done ? .done : .open) && a.scheduledDate == nil)
    }

    @Test func detailsOpenAsTheInspectorShowsThem() {
        let a = item("Call", .action)
        let b = item("Email", .action)
        model.selection = [a.id]
        #expect(model.canEdit(.title) && model.canEdit(.field(.waitingFor)) && model.canEdit(.field(.due)))
        model.selection = [a.id, b.id]
        #expect(!model.canEdit(.title))
        #expect(model.canEdit(.field(.area)) && model.canEdit(.field(.timeEstimate)) && model.canEdit(.field(.waitingFor)))
        model.selection = []
        #expect(!model.canEdit(.field(.area)))
    }

    @Test func aDetailOpensInTheInspectorForTheOpenItem() {
        let a = item("A", .action)
        let b = item("B", .action)
        model.selection = [a.id]
        model.activeWindow = WindowState(root: .item(b.id))
        model.showsInspector = false
        model.edit(.field(.due))
        #expect(model.selection == [a.id], "the main list's selection is left as it was")
        #expect(model.commandItems.map(\.id) == [b.id])
        #expect(model.showsInspector)
        #expect(model.detailRequest == .field(.due))
    }

    @Test func rowsMoveWithinThePartOfTheListShowing() {
        let a = item("A", .action)
        let b = item("B", .action)
        let c = item("C", .action)
        a.sortOrder = 0
        b.sortOrder = 1
        c.sortOrder = 2
        model.arrangeableRows = [
            ListRow.rows([a, b], subtasks: model.subtaskRows(standsAlone: true)), ListRow.rows([c], subtasks: model.subtaskRows(standsAlone: true)),
        ]
        #expect(model.can(.arrange(.up), [b]) && !model.can(.arrange(.up), [a]))
        #expect(!model.can(.arrange(.down), [b, c]), "in two parts")
        model.perform(.arrange(.up), [b])
        #expect([a, b].sorted(by: Item.inListOrder).map(\.title) == ["B", "A"])
        #expect(model.undoManager?.undoActionName == "Move Up")
        model.activeWindow = WindowState(root: .item(a.id))
        #expect(!model.can(.arrange(.down), [b]), "not while an item is open")
        model.activeWindow = model.mainWindow
        model.arrangeableRows = []
        #expect(!model.can(.arrange(.down), [b]), "not in a list whose rows don't move")
    }

    @Test func rowsPutUnderATaskAreHeldUnderItAndCanBeUndone() {
        let task = item("Paint the shed", .action)
        let moved = item("Buy brushes", .action)
        task.sortOrder = 0
        moved.sortOrder = 1
        model.arrangeableRows = [ListRow.rows([task, moved], subtasks: model.subtaskRows(standsAlone: true))]
        model.selection = [moved.id]
        model.perform(.arrange(.intoAbove), [moved])
        #expect(moved.parent === task)
        #expect(model.hold?.rows == [moved.id] && model.hold?.task == task.id && model.hold?.name == "Move Into Task Above")
        #expect(model.keptWhileHeld == [task.id])
        #expect(model.selection == [moved.id])
        model.undoMoveUnderTask()
        #expect(moved.parent == nil)
        #expect(model.hold == nil)
    }

    @Test func droppingIntoAnotherContextMovesItThere() throws {
        let calls = Context(name: "Calls")
        let errands = Context(name: "Errands")
        model.context.insert(calls)
        model.context.insert(errands)
        let a = item("A", .action)
        a.contexts = [calls]
        let b = item("B", .action)
        b.contexts = [errands]
        let groups = ActionsList.groups([a, b], by: .context, today: model.today, doneSince: nil)
        let sections = groups.map { ListRow.rows($0.items, subtasks: model.subtaskRows(standsAlone: true)) }
        model.arrangeableRows = sections
        let from = try #require(groups.first { $0.items.contains(a) })
        let into = try #require(groups.firstIndex { $0.items.contains(b) })
        let payload = model.dragged(a, from: from.dropGroup)
        model.drop([payload], at: 0, in: sections[into], into: groups[into].dropGroup)
        #expect(a.contexts?.map(\.name) == ["Errands"])
        #expect(model.undoManager?.undoActionName == "Move")
    }

    @Test func aGroupThatCantBeGivenRowsTakesNoneFromAnother() {
        let a = item("A", .inbox)
        let b = item("B", .inbox)
        a.sortOrder = 1
        b.sortOrder = 0
        let today = DropGroup(id: "inbox-today", headings: [])
        let earlier = DropGroup(id: "inbox-earlier", headings: [])
        let rows = ListRow.rows([b], subtasks: model.subtaskRows(standsAlone: true))
        model.arrangeableRows = [ListRow.rows([a], subtasks: model.subtaskRows(standsAlone: true)), rows]
        let payload = model.dragged(a, from: today)
        model.drop([payload], at: 0, in: rows, into: earlier)
        #expect(a.sortOrder == 1 && b.sortOrder == 0)
    }

    @Test func aListSortedOtherwiseCantBeReorderedByHand() {
        let a = item("A", .waiting)
        let b = item("B", .waiting)
        a.sortOrder = 0
        b.sortOrder = 1
        model.arrangeableRows = [ListRow.rows([a, b], subtasks: model.subtaskRows(standsAlone: true))]
        model.arrangeableReorders = false
        #expect(!model.can(.arrange(.up), [b]))
        #expect(model.can(.arrange(.intoAbove), [b]))
    }
}
