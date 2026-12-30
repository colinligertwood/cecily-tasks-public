import AppKit
import SwiftData
import SwiftUI
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Selected rows held where they show after a change, the selection after rows leave a list, and
/// editing the selected rows' details on them.
@MainActor
struct HoldingTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
    }

    func item(_ title: String, _ list: Bucket = .action) -> Item {
        let item = Item(title: title, bucket: list)
        model.context.insert(item)
        model.save()
        return item
    }

    @Test func aChangedSelectedRowIsHeldUntilTheSelectionChanges() {
        let a = item("A")
        let b = item("B")
        model.selection = [a.id]
        model.edit([a], named: ItemField.due.undoName) { $0.setDay(model.today.adding(days: 1), for: .due) }
        #expect(model.hold?.rows == [a.id] && model.hold?.task == nil)
        model.edit([a], named: ItemField.energy.undoName) { $0.setEnergy(.low) }
        #expect(model.hold?.rows == [a.id], "held still")
        model.selection = [b.id]
        #expect(model.hold == nil)
    }

    @Test func aRowRaisedWhileDoneIsHiddenStaysUntilAnotherIsSelected() {
        let meeting = item("Stand-up", .reference)
        meeting.calendarEventID = "series-stand-up"
        let invoice = item("Invoice")
        let other = item("Other")
        _ = Raisings.add([invoice, other], at: meeting, in: model.context)
        model.save()
        model.showsDone = false
        model.toggleRaised(invoice, at: meeting)
        #expect(model.hold?.rows == [invoice.id])
        #expect(ToRaiseList(meeting, model: model).rows.map(\.item.title) == ["Invoice", "Other"], "held in place")
        model.releaseHold()
        #expect(ToRaiseList(meeting, model: model).rows.map(\.item.title) == ["Other"])
    }

    @Test func aRowMarkedDoneIsLetGoWhenOtherDaysArePicked() {
        let a = item("A")
        model.showsDoneHere = false
        model.go(to: .agenda)
        model.toggleDone([a])
        #expect(model.hold?.rows == [a.id] && model.selection.isEmpty)
        model.pick(DayRun(model.today.adding(days: 1)))
        #expect(model.hold == nil)
    }

    @Test func aChangeToAnItemNotSelectedHoldsNothing() {
        let a = item("A")
        let b = item("B")
        model.selection = [b.id]
        model.edit([a], named: ItemField.due.undoName) { $0.setDay(model.today, for: .due) }
        #expect(model.hold == nil)
    }

    /// What lets go of a held row, besides choosing another.
    enum LetGo: CaseIterable {
        case showingHidden, filteringActions, trashing, movingDown
    }

    @Test(arguments: LetGo.allCases)
    func aHeldRowIsLetGo(by change: LetGo) {
        let a = item("A")
        let b = item("B")
        a.sortOrder = 0
        b.sortOrder = 1
        model.arrangeableRows = [ListRow.rows([a, b], subtasks: model.subtaskRows(standsAlone: true))]
        model.selection = [a.id]
        model.edit([a], named: ItemField.timeEstimate.undoName) { $0.setTimeEstimate(.fiveMinutes) }
        #expect(model.hold?.rows == [a.id])
        switch change {
        case .showingHidden:
            model.showsHidden.toggle()
            #expect(model.hold == nil)
            model.showsHidden.toggle()
        case .filteringActions:
            model.actionsFilter = ActionsFilter()
            #expect(model.hold == nil)
        case .trashing:
            model.perform(.trash, [a])
            #expect(model.hold == nil)
            #expect(model.keptSelection(before: [a.id, b.id], now: [b.id]) == [b.id], "the next row is selected")
        case .movingDown:
            model.perform(.arrange(.down), [a])
            #expect(model.hold == nil, "so it moves")
        }
    }

    @Test func aHeldRowStaysWhereItShowedUntilLetGo() {
        let a = item("A")
        let b = item("B")
        let holder = RowHolder<String, String>()
        let before = [("Calls", [ListRow(item: a), ListRow(item: b)]), ("Errands", [])]
        _ = holder.rows(before, hold: model.hold, key: \.self)
        model.selection = [a.id]
        model.edit([a], named: ItemField.timeEstimate.undoName) { $0.setTimeEstimate(.fiveMinutes) }
        let after = [("Calls", [ListRow(item: b)]), ("Errands", [ListRow(item: a)])]
        let held = holder.rows(after, hold: model.hold, key: \.self)
        #expect(held.map { $0.1.map(\.item.title) } == [["A", "B"], []])
        model.selection = []
        let caughtUp = holder.rows(after, hold: model.hold, key: \.self)
        #expect(caughtUp.map { $0.1.map(\.item.title) } == [["B"], ["A"]])
    }

    @Test func whoItsWaitingForIsOneStepToUndo() {
        let a = item("A", .waiting)
        model.edit([a], named: ItemField.waitingFor.undoName) { $0.setWaitingFor("Sam") }
        #expect(model.undoManager?.undoActionName == "Change Waiting")
        model.undoManager?.undo()
        #expect(a.waitingOn == nil)
    }

    /// A list's rows, keeping what they're asked to edit.
    private final class Rows: RowEditor {
        var asked: [(request: DetailRequest, items: Set<UUID>)] = []

        func edit(_ request: DetailRequest, of items: [Item]) { asked.append((request, Set(items.map(\.id)))) }
    }

    @Test func theSelectedRowsDetailsAreEditedOnThem() {
        let a = item("A")
        let b = item("B")
        let rows = Rows()
        model.mainWindow.rowEditor = rows
        model.selection = [a.id, b.id]
        model.edit(.field(.due))
        model.edit(.title)
        #expect(rows.asked.count == 1, "two titles can't be edited at once")
        #expect(rows.asked.first?.request == .field(.due) && rows.asked.first?.items == [a.id, b.id])
        #expect(!model.mainWindow.showsInspector && model.mainWindow.detailRequest == nil)
    }

    @Test func theListKeyAsksForTheListOfTheRow() {
        let a = item("A")
        let rows = Rows()
        model.mainWindow.rowEditor = rows
        model.selection = [a.id]
        #expect(KeyCommand.opening(.list)?.chord == KeyboardShortcut("l", modifiers: [.shift, .command]))
        model.edit(.list)
        #expect(rows.asked.map(\.request) == [.list])
        #expect(DetailChoices.list(of: [a], model: model).choices.filter(\.isOn).map(\.name) == [Bucket.action.moveToTitle(for: [a])])
    }

    @Test func aDialogsPicksChangeNothingUntilTheyDiffer() {
        let several = ChoicePicks(choices([true, false, false], takesSeveral: true))
        var ticked = several
        ticked.toggle(0)
        ticked.toggle(2)
        #expect(several.changed.isEmpty && ticked.on == [2] && ticked.changed == [0, 2])
        ticked.toggle(0)
        #expect(ticked.changed == [2], "a choice ticked again is as it was")
        var one = ChoicePicks(choices([false, true, false]))
        one.pick(2)
        #expect(one.on == [2] && one.changed == [2])
        one.pick(1)
        #expect(one.changed.isEmpty)
        one.clear()
        #expect(one.on.isEmpty && one.changed.isEmpty)
    }

    private func choices(_ on: [Bool], takesSeveral: Bool = false) -> Choices {
        Choices(on.enumerated().map { index, isOn in Choices.Choice("\(index)", isOn: isOn) {} }, takesSeveral: takesSeveral)
    }

    @Test func aRowsMenuHasTheDetailsOfTheItemMenuForItsRows() throws {
        let a = item("A")
        let rows = Rows()
        model.mainWindow.rowEditor = rows
        var selected: Set<UUID> = []
        let menu = NSMenu()
        RowMenuItem.fill(
            menu,
            with: [
                RowMenuItem.details(of: [a], model: model) {
                    selected = $0
                    self.model.selection = $0
                }
            ])
        let details = try #require(menu.items.first?.submenu)
        let bar = MainMenu.make(model: model, commands: MenuCommands())
        let inBar = try #require(bar.item(withTitle: "Item")?.submenu?.item(withTitle: "Details")?.submenu)
        #expect(details.items.map(\.title) == inBar.items.map(\.title))
        let due = try #require(details.item(withTitle: "Due…"))
        #expect(due.isEnabled)
        _ = due.target?.perform(due.action)
        #expect(selected == [a.id])
        #expect(rows.asked.map(\.request) == [.field(.due)])
    }

    @Test func aTrashedItemHasNoListToChoose() {
        let a = item("A")
        model.perform(.trash, [a])
        model.selection = [a.id]
        #expect(!model.canEdit(.list))
    }
}
