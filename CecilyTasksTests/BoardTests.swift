import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// The Overview's board: which column each row shows in, moving rows between columns, and going
/// to and from it.
@MainActor
struct BoardTests {
    let model: AppModel
    let places = BoardPlaces()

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

    /// The board's rows as it works them out now.
    func board() throws -> BoardRows {
        BoardRows(try model.context.fetch(FetchDescriptor<Item>()), model: model, places: places)
    }

    func ids(_ rows: [ListRow]) -> [UUID] { rows.map(\.id) }

    @Test func eachItemIsInTheColumnFurthestAlong() throws {
        let captured = item("Insurance letter", .inbox)
        let action = item("Call the bank", .action)
        let waiting = item("Quote for the fence", .waiting)
        let later = item("Book the MOT", .action)
        later.scheduledDate = model.today.adding(days: 5).storedDate
        model.save()
        let rows = try board()
        #expect(ids(rows.inbox) == [captured.id])
        #expect(Set(ids(rows.actions)) == [action.id, later.id], "a later day's too, in one stack")
        #expect(ids(rows.waiting) == [waiting.id])
    }

    @Test func aSubtaskIsATileOfItsOwnBesideItsTask() throws {
        let task = item("Move house", .action)
        let step = item("Book the van", .action)
        step.parent = task
        model.save()
        let rows = try board().actions
        #expect(Set(ids(rows)) == [task.id, step.id])
        #expect(rows.allSatisfy { $0.depth == 0 && $0.under == nil })
    }

    @Test func aRowDraggedToAnotherColumnMovesThereAtOnceStillSelected() throws {
        let waiting = item("Quote for the fence", .waiting)
        _ = try board()
        places.moving[waiting.id] = .today
        #expect(model.drop([ItemsDrag(ids: [waiting.id])], into: .today))
        let rows = try board()
        #expect(ids(rows.today) == [waiting.id] && rows.waiting.isEmpty)
        #expect(model.selection == [waiting.id])
        #expect(waiting.waitingOn == nil && waiting.day(.scheduled) == model.today)
    }

    @Test func aTileDroppedBetweenTwoGoesBetweenThem() throws {
        let first = item("Call the bank", .action)
        let second = item("Pay the gas bill", .action)
        for item in [first, second] { item.scheduledDate = model.today.storedDate }
        first.sortOrder = 1
        second.sortOrder = 2
        let captured = item("Insurance letter", .inbox)
        model.save()
        let today = try board().today
        #expect(ids(today) == [first.id, second.id])
        places.moving[captured.id] = .today
        #expect(model.drop([ItemsDrag(ids: [captured.id])], into: .today, at: 1, in: today, of: [today]))
        #expect(ids(try board().today) == [first.id, captured.id, second.id])
    }

    @Test func aTileDroppedAmongActionsGoesThereWithItsOwnDetails() throws {
        let calls = try #require(try model.context.fetch(FetchDescriptor<Context>()).first { $0.name == "Calls" })
        let ring = item("Ring the vet", .action)
        ring.contexts = [calls]
        let captured = item("Insurance letter", .inbox)
        model.save()
        let actions = try board().actions
        places.moving[captured.id] = .actions
        #expect(model.drop([ItemsDrag(ids: [captured.id])], into: .actions, at: 0, in: actions, of: [actions]))
        #expect(captured.list == .action && (captured.contexts ?? []).isEmpty)
        #expect(ids(try board().actions) == [captured.id, ring.id])
    }

    @Test func anActionCanBeDroppedOnEveryOtherColumn() {
        let action = item("Call the bank", .action)
        #expect([OverviewColumn.inbox, .today, .waiting, .doneToday].allSatisfy { model.canDrop([action.id], on: $0) })
    }

    @Test func aTileDroppedOnTheInboxGoesBackThereWithItsDetails() throws {
        let waiting = item("Quote for the fence", .waiting)
        _ = try board()
        places.moving[waiting.id] = .inbox
        #expect(model.drop([ItemsDrag(ids: [waiting.id])], into: .inbox))
        #expect(ids(try board().inbox) == [waiting.id])
        #expect(waiting.list == .inbox && waiting.waitingOn == "Sam")
    }

    @Test func aRowACommandMovesToAnotherColumnHoldsItsPlaceWhileSelected() throws {
        let action = item("Call the bank", .action)
        model.selection = [action.id]
        _ = try board()
        model.perform(.today, [action])
        #expect(ids(try board().actions) == [action.id], "it stays while it's selected")
        model.selection = []
        let rows = try board()
        #expect(ids(rows.today) == [action.id] && rows.actions.isEmpty)
    }

    @Test func aRowACommandTakesOffTheBoardLeavesAtOnce() throws {
        let action = item("Call the bank", .action)
        model.selection = [action.id]
        _ = try board()
        model.perform(.move(.someday), [action])
        #expect(try board().actions.isEmpty)
    }

    /// Five columns and their lines at 281 apiece fill 1,405, and at 174 apiece 870. Each folded
    /// strip and its line takes 37: four open at 174 and a strip fill 733, three and two strips
    /// 596, two and three strips 459, and one and four strips 322.
    @Test(arguments: [
        (CGFloat(2_000), 5, CGFloat(280)),
        (1_405, 5, 280),
        (1_404, 5, 279),
        (984, 5, 195),
        (870, 5, 173),
        (869, 4, 207),
        (733, 4, 173),
        (732, 3, 218),
        (596, 3, 173),
        (595, 2, 241),
        (459, 2, 173),
        (458, 1, 280),
        (322, 1, 173),
        (100, 1, 173),
    ])
    func columnsShareTheBoardBetweenTheirLeastAndMostWidthsAndTheRestFold(_ width: CGFloat, _ count: Int, _ columnWidth: CGFloat) {
        let fitting = fitting(in: width)
        let open = Set(BoardColumnPlace.byImportance.prefix(count))
        #expect(fitting.columns.count == count && fitting.width == columnWidth)
        #expect(fitting.columns == BoardColumnPlace.allCases.filter(open.contains))
        #expect(fitting.folded == Set(BoardColumnPlace.allCases).subtracting(open))
    }

    @Test func aStripClickedOpenStaysOpenBeforeTheOthers() {
        let fitting = fitting(in: 595, first: .items(.waiting))
        #expect(fitting.columns == [.items(.today), .items(.waiting)])
        #expect(fitting.folded == [.items(.inbox), .items(.actions), .items(.doneToday)])
    }

    @Test func columnsFoldedByHandArentFoldedForRoom() {
        let fitting = fitting(in: 733, folded: [.items(.doneToday)])
        #expect(fitting.columns == [.items(.inbox), .items(.actions), .items(.today), .items(.waiting)])
        #expect(fitting.folded.isEmpty && fitting.width == 173)
    }

    private func fitting(in width: CGFloat, folded: Set<BoardColumnPlace> = [], first: BoardColumnPlace? = nil) -> (
        columns: [BoardColumnPlace], folded: Set<BoardColumnPlace>, width: CGFloat
    ) {
        OverviewController.fitting(BoardColumnPlace.allCases, folded: folded, first: first, in: width)
    }

    @Test(arguments: [
        (0, 0, String?.none, false),
        (4, 0, "4", false),
        (0, 5, "0 of 5", false),
        (5, 5, "5 of 5", false),
        (6, 5, "6 of 5", true),
    ])
    func todaysHeadingCountsAgainstItsLimit(_ count: Int, _ limit: Int, _ text: String?, _ isOver: Bool) {
        let counted = BoardColumnPlace.counted(count, limit: limit)
        #expect(counted?.text == text && (counted?.isOver ?? false) == isOver)
    }

    @Test func eachColumnStartsQuickEntryWithItsOwnDetails() {
        let today = AppModel.entry(for: .today, today: model.today)
        #expect(today.defaults.bucket == .chosen(.action) && today.defaults.scheduled == .chosen(model.today) && today.page == .agenda)
        #expect(AppModel.entry(for: .waiting, today: model.today).defaults.bucket == .chosen(.waiting))
        #expect(AppModel.entry(for: .inbox, today: model.today).defaults.bucket == .chosen(.inbox))
        #expect(OverviewColumn.allCases.filter { AppModel.entry(for: $0, today: model.today).done } == [.doneToday])
    }

    @Test func everyColumnStartsQuickEntryWithWhatTheFilterNarrowsItTo() {
        let filter = ActionsFilter(energy: .low)
        let narrowed = OverviewColumn.allCases.filter { AppModel.entry(for: $0, today: model.today, filter: filter).defaults.energy == .chosen(.low) }
        #expect(narrowed == OverviewColumn.allCases)
    }

    @Test func aFilterToAContextThatsDeletedNarrowsNoLonger() throws {
        let garden = Context(name: "Garden", symbol: "leaf")
        model.context.insert(garden)
        model.save()
        model.actionsFilter.context = garden.id
        #expect(model.actionsFilter.context == garden.id)
        model.context.delete(garden)
        model.save()
        #expect(model.actionsFilter.isEmpty && model.actionsFilterSummary.isEmpty)
    }

    @Test func anItemAddedDoneIsInDoneTodayAndOneUndoTakesItAway() throws {
        #expect(model.add(entry: "Rang the plumber", details: CaptureDetails(), defaults: .list(.action), done: true))
        #expect(try board().done.map(\.item.title) == ["Rang the plumber"])
        model.undoManager?.undo()
        #expect(try model.context.fetch(FetchDescriptor<Item>()).allSatisfy { $0.title != "Rang the plumber" })
    }

    @Test(arguments: [
        (OverviewColumn.actions, 1, OverviewColumn?.some(.today)),
        (.actions, -1, .inbox),
        (.inbox, -1, nil),
        (.waiting, 1, nil),
        (.doneToday, 1, nil),
    ])
    func theColumnBesideIsTheNextShown(_ column: OverviewColumn, _ step: Int, _ beside: OverviewColumn?) {
        #expect(OverviewColumn.beside(column, step: step, among: [.inbox, .actions, .today, .waiting]) == beside)
    }

    @Test func choosingAListLeavesTheOverview() {
        model.go(to: .overview)
        #expect(model.showsOverview && model.selection.isEmpty)
        model.go(to: .inbox)
        #expect(!model.showsOverview && model.page == .inbox)
    }
}
