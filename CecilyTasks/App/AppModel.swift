import Foundation
import OSLog
import Observation
import SwiftData
import TasksCore

/// Rows being dragged: their items, and the group of the list they were dragged from, when it has
/// groups.
struct Drag {
    var ids: [UUID] = []
    var from: DropGroup?
}

/// Something open in the list's place: an item, or a calendar event.
enum Opened: Hashable {
    case item(UUID)
    case event(CalendarEvent)
}

/// One window's state: what's open in it, the last on top, the subtasks selected in it, whether
/// its inspector shows, and its undo manager; and in the main window, its list's selection and
/// held rows, the lists it shows, and what its calendar shows. Each item or event has a window or a panel of its own, with
/// that one open in it (`root`). `AppModel.setOpened(_:in:)` changes what's open.
@MainActor
@Observable
final class WindowState {
    let root: Opened?
    fileprivate(set) var opened: [Opened]
    /// The window's undo manager, which every decision made in it is registered with, for Edit ▸
    /// Undo and Redo.
    @ObservationIgnored var undoManager: UndoManager?
    /// The items selected in the list the window shows.
    var selection: Set<UUID> = []
    /// Selected rows kept where they show after a change, until the selection changes.
    var hold: Hold?
    /// The rows the last command took out of their list, so the selection moves on from them.
    @ObservationIgnored var takenOut: Set<UUID> = []
    /// The rows of the list the window shows, by part, which the Item menu can move; empty when
    /// they can't be moved. The list gives them as it shows them.
    @ObservationIgnored var arrangeableRows: [[ListRow]] = []
    /// Whether the list the window shows can be put in order by hand, which a list sorted
    /// otherwise can't.
    @ObservationIgnored var reordersRows = true
    /// The calendar's month, which Go to Date… gives the keyboard.
    @ObservationIgnored weak var monthGrid: MonthGridView?
    /// The selection IDs of the events the calendar shows.
    @ObservationIgnored var calendarEvents: Set<UUID> = []
    /// The Overview's moves of the selected tiles to the column beside theirs, while the window
    /// shows it.
    @ObservationIgnored var boardMoves: BoardMoves?
    /// Opens a detail's editor on a row of the list or the board the window shows.
    @ObservationIgnored weak var rowEditor: RowEditor?
    /// The subtasks selected in the open item, which the inspector shows in place of the item.
    var openSubtasks: Set<UUID> = []
    /// Whether an item's window shows its inspector.
    var showsInspector = false
    /// Whether an item's window shows its journal in place of its notes.
    var showsJournal = false
    /// The detail asked for in the window's inspector, until the inspector has opened it.
    var detailRequest: DetailRequest?
    /// The written journal entry the window edits, in place of an item (`JournalEntryWindows`).
    var entry: UUID?

    init(root: Opened? = nil) {
        self.root = root
        opened = root.map { [$0] } ?? []
    }
}

/// What the windows share: the store, sync, capture, and filing decisions with their undo.
/// Every change is saved as it's made, in the main context, which also sees what sync writes.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let cloudSync: CloudSync

    /// Whether Clear Done Items… is open.
    var isClearingDone = false
    /// The days picked in the main window's calendar, which Agenda and the Journal show (`days`);
    /// nil for today.
    var pickedDays: DayRun?
    /// The first day of the month the calendar shows (`month`); nil for today's.
    var pickedMonth: LocalDate?
    /// The item whose journal the Journal shows in place of a day's, when it can't be opened.
    var journalItem: UUID?
    /// The list showing.
    var page: Page = AppModel.remembered(AppModel.agendaAsBoardKey) ? .overview : .agenda
    /// What's open in the main window.
    let mainWindow = WindowState()
    /// What's open in the window in front, which opening, going back and the Item menu act on.
    var activeWindow: WindowState
    /// What's open in the window in front, the last on top; in the main window, empty while the
    /// list shows.
    var opened: [Opened] {
        get { activeWindow.opened }
        set { setOpened(newValue, in: activeWindow) }
    }
    /// The item on top of what's open in the window in front; `open(_:)` opens one.
    var openItem: UUID? {
        if case .item(let id) = opened.last { id } else { nil }
    }
    /// The calendar event on top of what's open in the window in front, in place of an item.
    var openEvent: CalendarEvent? {
        if case .event(let event) = opened.last { event } else { nil }
    }
    /// The subtasks selected in the open item in front, which the inspector shows in place of the
    /// item.
    var openSubtasks: Set<UUID> {
        get { activeWindow.openSubtasks }
        set { activeWindow.openSubtasks = newValue }
    }
    /// The items selected in the main window's list. Choosing others lets go of any held rows.
    var selection: Set<UUID> {
        get { mainWindow.selection }
        set {
            let before = mainWindow.selection
            mainWindow.selection = newValue
            if newValue != before { releaseHold() }
        }
    }
    /// The area the lists are narrowed to, or nil for every area.
    var area: UUID? {
        didSet { hold = nil }
    }
    /// What the Inbox, Tasks and Someday are narrowed to (`Page.isFiltered`), from their filter
    /// bar: as it was chosen, without a context that's since been deleted, with the items the
    /// search index found for its words.
    var actionsFilter: ActionsFilter {
        get {
            var filter = chosenActionsFilter
            filter.indexed = indexed(filter.words, in: .own)
            guard let id = filter.context else { return filter }
            var descriptor = FetchDescriptor<Context>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard ((try? context.fetchCount(descriptor)) ?? 0) == 0 else { return filter }
            filter.context = nil
            return filter
        }
        set {
            var chosen = newValue
            chosen.indexed = nil
            chosenActionsFilter = chosen
        }
    }
    /// The store's search index, kept current by the store (`SearchIndexing`); nil when it
    /// couldn't be opened, and searches read every item.
    @ObservationIgnored var searchIndex: SearchIndex?
    /// Goes up each time the search index has caught up with the store, so what's built on it is
    /// worked out again.
    var searchRevision = 0

    /// The items the search index found with every word of `words` in `scope`; nil while it
    /// isn't ready or there are no words, for the searches to read every item.
    func indexed(_ words: String, in scope: SearchIndex.Scope) -> Set<UUID>? {
        _ = searchRevision
        return searchIndex?.items(withWords: words, in: scope)
    }

    /// The items the search index found with every word of `words` in everything, each with the
    /// words around where they're found, for search.
    func indexedExcerpts(_ words: String) -> [UUID: String]? {
        _ = searchRevision
        return searchIndex?.excerpts(withWords: words)
    }

    /// The journal entries and days' records the search index found with every word of `words`.
    func indexedJournal(_ words: String) -> SearchIndex.JournalFound? {
        _ = searchRevision
        return searchIndex?.journal(withWords: words)
    }
    private var chosenActionsFilter = ActionsFilter() {
        didSet { hold = nil }
    }
    /// The words Notes, Meetings and the Trash are each narrowed to, from their filter field, by page.
    var listWords: [Page: String] = [:] {
        didSet { hold = nil }
    }
    /// The contexts `actionsFilter` can be narrowed to, in Settings' order: those not hidden, and
    /// the one it's narrowed to.
    var filterContexts: [Context] {
        let contexts = (try? context.fetch(FetchDescriptor<Context>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        return contexts.filter { !$0.isHidden || $0.id == actionsFilter.context }
    }
    /// What `actionsFilter` narrows to, in a few words: "Calls · up to 15 min · low energy".
    var actionsFilterSummary: String {
        let name = actionsFilter.context.flatMap { id in filterContexts.first { $0.id == id }?.name }
        return actionsFilter.summary(context: name)
    }
    /// Whether the inspector is shown in the item's window in front.
    var showsInspector: Bool {
        get { activeWindow.showsInspector }
        set { activeWindow.showsInspector = newValue }
    }
    /// The search field's words.
    var searchText = ""
    /// Whether the search field is open and has the focus.
    var isSearching = false
    /// What search is narrowed to beyond its words.
    var searchFilter = ItemSearch.Filter()
    /// Whether the search field has no words in it, so there's nothing to find.
    var isSearchEmpty: Bool { searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Whether the lists show items hidden until a later day, dimmed (Show Hidden), remembered
    /// on the device.
    var showsHidden = AppModel.remembered(AppModel.showsHiddenKey) {
        didSet {
            Self.remember(showsHidden, AppModel.showsHiddenKey)
            hold = nil
        }
    }
    /// Whether every task in the lists has its subtasks nested under it (Show Subtasks),
    /// remembered on the device. Changing it opens or folds every task again.
    var showsSubtasks = AppModel.remembered(AppModel.showsSubtasksKey) {
        didSet {
            Self.remember(showsSubtasks, AppModel.showsSubtasksKey)
            openedTasks = []
            foldedTasks = []
            hold = nil
        }
    }
    /// The tasks opened by their arrows while Show Subtasks is off, and those folded while it's
    /// on, while the app runs.
    private(set) var openedTasks: Set<UUID> = []
    private(set) var foldedTasks: Set<UUID> = []

    /// Whether `item` has its subtasks nested under it in the lists.
    func showsSubtasks(of item: Item) -> Bool {
        showsSubtasks ? !foldedTasks.contains(item.id) : openedTasks.contains(item.id)
    }

    /// Folds `item`'s subtasks away when they're showing under it, and shows them when they're not.
    func toggleSubtasks(of item: Item) {
        if showsSubtasks {
            foldedTasks.formSymmetricDifference([item.id])
        } else {
            openedTasks.formSymmetricDifference([item.id])
        }
        hold = nil
    }
    /// Whether the lists keep what's done today, struck through (Show Done), remembered on the
    /// device.
    var showsDone = !AppModel.remembered(AppModel.hidesDoneKey) {
        didSet {
            Self.remember(!showsDone, AppModel.hidesDoneKey)
            hold = nil
        }
    }
    /// Whether an open item's or event's subtasks include those done before today, or every done
    /// one while Show Done is off (the Subtasks heading's Show Done), remembered on the device.
    var showsDoneSubtasks = AppModel.remembered(AppModel.showsDoneSubtasksKey) {
        didSet { Self.remember(showsDoneSubtasks, AppModel.showsDoneSubtasksKey) }
    }
    /// Whether the weekly review's Agenda shows every event of each stop, or folds those after the
    /// first few away (Show All), remembered on the device.
    var showsAllEvents = AppModel.remembered(AppModel.showsAllEventsKey) {
        didSet { Self.remember(showsAllEvents, AppModel.showsAllEventsKey) }
    }
    /// How Tasks is grouped (its filter bar's Group By), by context to start with, remembered on
    /// the device.
    var actionsGrouping = AppModel.grouping(ActionsGrouping.key) ?? .context {
        didSet { Self.remember(actionsGrouping, ActionsGrouping.key) }
    }
    /// How the Inbox is grouped: by the day each item came in while nil, as it is to start with,
    /// remembered on the device.
    var inboxGrouping: ActionsGrouping? = AppModel.grouping(AppModel.inboxGroupingKey) {
        didSet { Self.remember(inboxGrouping, AppModel.inboxGroupingKey) }
    }
    /// How Someday is grouped, by area to start with, remembered on the device.
    var somedayGrouping = AppModel.grouping(AppModel.somedayGroupingKey) ?? .area {
        didSet { Self.remember(somedayGrouping, AppModel.somedayGroupingKey) }
    }
    /// How the Trash is grouped, by when each item was trashed to start with, remembered on the
    /// device.
    var trashGrouping = AppModel.defaults?.string(forKey: AppModel.trashGroupingKey).flatMap(TrashGrouping.init) ?? .trashed {
        didSet { Self.defaults?.set(trashGrouping.rawValue, forKey: AppModel.trashGroupingKey) }
    }
    /// Whether Agenda shows as the board (`Page.overview`) rather than its list, remembered on the
    /// device; changing it while Agenda shows switches between them.
    var agendaAsBoard = AppModel.remembered(AppModel.agendaAsBoardKey) {
        didSet {
            guard agendaAsBoard != oldValue else { return }
            Self.remember(agendaAsBoard, AppModel.agendaAsBoardKey)
            if agendaAsBoard, page == .agenda, !isReviewing { show(.overview) }
            if !agendaAsBoard, page == .overview { show(.agenda) }
        }
    }
    /// Whether Agenda's list keeps what's done today, struck through (Agenda's own Show Done),
    /// remembered on the device.
    var agendaShowsDone = !AppModel.remembered(AppModel.agendaHidesDoneKey) {
        didSet {
            Self.remember(!agendaShowsDone, AppModel.agendaHidesDoneKey)
            hold = nil
        }
    }
    /// The page going to Agenda shows: the board while Agenda is shown that way, except in the
    /// weekly review, which works through Agenda's list.
    var agendaPage: Page { agendaAsBoard && !isReviewing ? .overview : .agenda }
    /// The Show Done of the page showing: Agenda's own on Agenda, and the lists' everywhere else.
    /// The board always shows what's done, in Done Today.
    var showsDoneHere: Bool {
        get { page == .agenda ? agendaShowsDone : page == .overview ? true : showsDone }
        set {
            if page == .agenda { agendaShowsDone = newValue } else if page != .overview { showsDone = newValue }
        }
    }
    /// Whether the main window shows the Overview, Agenda's board.
    var showsOverview: Bool { page == .overview }
    /// The Overview's moves of the selected tiles to the column beside theirs, while the main
    /// window shows it, for the Item menu's Move to Next Column and Move to Previous Column.
    var boardMoves: BoardMoves? { mainWindow.boardMoves }
    /// The updates being written, by the item they're about, nil for the day's
    /// (`journalUpdate(for:making:)`).
    @ObservationIgnored var journalUpdates: [UUID?: JournalUpdate] = [:]
    /// What's been written in each item's journal, for search (`writtenJournals`).
    @ObservationIgnored var journalTexts: WrittenJournals?
    /// How many items the Overview's Today column holds before its count says it's over, 0 for no
    /// limit (View ▸ Limit Today), remembered on the device.
    var todayLimit = AppModel.defaults?.integer(forKey: AppModel.todayLimitKey) ?? 0 {
        didSet { Self.defaults?.set(todayLimit, forKey: AppModel.todayLimitKey) }
    }
    /// The limits View ▸ Limit Today offers.
    static let todayLimits = [3, 4, 5, 6, 8, 10]
    /// The items Move to Waiting is asking who they're waiting for.
    var askingWaitingFor: [Item]? {
        didSet { if askingWaitingFor != nil { sheetWindow = activeWindow } }
    }
    /// The move asking for the required details its items lack (`requiring`).
    var askingRequired: RequiredAsk? {
        didSet { if askingRequired != nil { sheetWindow = activeWindow } }
    }
    /// The path of the window in front when one of an item's sheets or panels was asked for,
    /// which shows it (`showsItemSheets(in:)`).
    private(set) var sheetWindow: WindowState?
    /// The detail asked for in the inspector of the window in front, until it has opened it.
    var detailRequest: DetailRequest? {
        get { activeWindow.detailRequest }
        set { activeWindow.detailRequest = newValue }
    }
    /// Whether the keyboard shortcuts' card is showing.
    var showsKeyCard = false
    /// What the save panel is open for.
    var exporting: ExportRequest? {
        didSet { if exporting != nil { sheetWindow = activeWindow } }
    }
    /// Whether the panel to choose an export to restore is open.
    var isChoosingRestore = false
    /// The backup chosen to restore, until it's restored or cancelled.
    var pendingRestore: PendingRestore?
    /// What a restore did, until that's been said.
    var restored: RestoreResult?
    /// What went wrong backing up or restoring, for an alert.
    var exportProblem: ExportProblem?
    /// The item Add Attachment… is choosing files for.
    var attachingTo: Item? {
        didSet { if attachingTo != nil { sheetWindow = activeWindow } }
    }
    /// Why the last files couldn't be added, until that's been said.
    var attachmentProblem: AttachmentProblem? {
        didSet { if attachmentProblem != nil { sheetWindow = activeWindow } }
    }
    /// Why the last change couldn't be saved, if it couldn't.
    private(set) var problem: String?
    /// The undo manager of the window in front, which every decision is registered with under its
    /// name, for Edit ▸ Undo and Redo.
    var undoManager: UndoManager? {
        get { activeWindow.undoManager }
        set { activeWindow.undoManager = newValue }
    }
    /// Goes up when the Share Sheet has added items, so the lists read them.
    private(set) var outsideRevision = 0
    /// The day it is, and when it started, by the day boundary in settings.
    let day: TasksDay
    /// The day it is. `refreshToday()` moves it on.
    var today: LocalDate { day.today }
    /// When each day starts, from the settings.
    var boundary: DayBoundary { day.boundary }
    /// Whether a weekly review is open, so the app is in review mode. `refreshReview()` updates it.
    private(set) var isReviewing = false
    /// When an item done since then is still in its list, struck through: the start of today
    /// while Show Done is on, or else never.
    var doneSince: Date { showsDone ? day.start : .distantFuture }
    /// When an item done since then is still on Agenda's list: the start of today while Agenda's
    /// Show Done is on, or else never.
    var agendaDoneSince: Date { agendaShowsDone ? day.start : .distantFuture }
    /// When an item done since then is in the board's Done Today: the start of today, whatever
    /// Show Done says.
    var boardDoneSince: Date { day.start }

    @ObservationIgnored private var outsideSaves: OutsideSaves
    @ObservationIgnored private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "editing")
    /// Goes up with each saved change to what's raised where, for lists to work out their rows again.
    var raisingsRevision = 0
    /// The drag under way, from when it started; only one can be.
    @ObservationIgnored var drag = Drag()
    /// The rows of the main window's list, by part, for moving them from the keyboard; empty when
    /// its rows can't be moved.
    var arrangeableRows: [[ListRow]] {
        get { mainWindow.arrangeableRows }
        set { mainWindow.arrangeableRows = newValue }
    }
    /// Whether the main window's list can be put in order by hand, which a list sorted otherwise
    /// can't.
    var arrangeableReorders: Bool {
        get { mainWindow.reordersRows }
        set { mainWindow.reordersRows = newValue }
    }
    /// Selected rows kept where they show in the main window's list after a change, until the
    /// selection changes.
    var hold: Hold? {
        get { mainWindow.hold }
        set { mainWindow.hold = newValue }
    }
    /// The rows the last command took out of the main window's list, so the selection moves on
    /// from them.
    var takenOut: Set<UUID> {
        get { mainWindow.takenOut }
        set { mainWindow.takenOut = newValue }
    }

    init(container: ModelContainer, cloudSync: CloudSync) {
        self.container = container
        self.cloudSync = cloudSync
        activeWindow = mainWindow
        day = TasksDay(context: container.mainContext)
        outsideSaves = OutsideSaves(container)
        refreshReview()
        deleteOldTrash()
        day.newDay = { [weak self] in
            self?.pickedDays = nil
            self?.pickedMonth = nil
            self?.releaseHold()
            self?.deleteOldTrash()
        }
    }

    var context: ModelContext { container.mainContext }

    /// Sets `today` from the clock and the settings; it moves on by itself as the next day starts.
    func refreshToday() {
        day.refresh()
    }

    /// Sets `isReviewing` from the store, after saves and sync.
    func refreshReview() {
        let open = WeeklyReview.current(reviews) != nil
        if open != isReviewing { isReviewing = open }
    }

    // MARK: Showing

    nonisolated static let showsHiddenKey = "shows-hidden"
    nonisolated static let showsSubtasksKey = "shows-subtasks"
    nonisolated static let showsDoneSubtasksKey = "shows-done-subtasks"
    nonisolated static let hidesDoneKey = "hides-done"
    nonisolated static let showsAllEventsKey = "shows-all-events"
    nonisolated static let todayLimitKey = "today-limit"
    nonisolated static let agendaAsBoardKey = "agenda-as-board"
    nonisolated static let inboxGroupingKey = "inbox-grouping"
    nonisolated static let somedayGroupingKey = "someday-grouping"
    nonisolated static let trashGroupingKey = "trash-grouping"
    nonisolated static let agendaHidesDoneKey = "agenda-hides-done"

    /// Where the view switches are remembered: nowhere while the app's tests run.
    private static var defaults: UserDefaults? {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil ? .standard : nil
    }

    private static func remembered(_ key: String) -> Bool { defaults?.bool(forKey: key) ?? false }

    private static func remember(_ value: Bool, _ key: String) { defaults?.set(value, forKey: key) }

    private static func grouping(_ key: String) -> ActionsGrouping? { defaults?.string(forKey: key).flatMap(ActionsGrouping.init) }

    private static func remember(_ grouping: ActionsGrouping?, _ key: String) {
        if let grouping { defaults?.set(grouping.rawValue, forKey: key) } else { defaults?.removeObject(forKey: key) }
    }

    /// How a list shows its subtasks, by Show Subtasks and Show Hidden: `standsAlone` for a list
    /// where a subtask can be by its own details while its task isn't.
    func subtaskRows(standsAlone: Bool) -> SubtaskRows {
        var rows = SubtaskRows(nests: showsSubtasks, standsAlone: standsAlone, today: today, doneSince: doneSince, showsHidden: showsHidden)
        rows.opensTask = taskOpening
        return rows
    }

    /// Which tasks have their subtasks nested under them, by Show Subtasks and the tasks opened or
    /// folded by their arrows.
    var taskOpening: (Item) -> Bool {
        let (all, opened, folded) = (showsSubtasks, openedTasks, foldedTasks)
        return { all ? !folded.contains($0.id) : opened.contains($0.id) }
    }

    /// `items`' rows as a list shows them, with `subtasks`: those at the top in the area the lists
    /// are narrowed to, and for a list that's `filtered`, narrowed by the filters
    /// (`ListRow.rows(_:subtasks:filter:keepingTop:)`).
    func listRows(_ items: [Item], subtasks: SubtaskRows, filtered: Bool = false) -> [ListRow] {
        let area = area
        return ListRow.rows(items, subtasks: subtasks, filter: filtered ? actionsFilter : ActionsFilter()) { $0.isIn(area: area) }
    }

    // MARK: Opening

    /// Sets what's open in `path`, keeping a window's own item or event first.
    func setOpened(_ opened: [Opened], in path: WindowState) {
        var opened = opened
        if let root = path.root, opened.first != root { opened.insert(root, at: 0) }
        let before = path.opened
        path.opened = opened
        guard opened.last != before.last else { return }
        path.openSubtasks = []
    }

    /// Opens `opened` in a window of its own. Nil does nothing.
    func open(_ opened: Opened?) {
        if let opened { openInWindow(opened) }
    }

    /// Opens an item or event in a window of its own.
    var openWindow: (WindowTarget) -> Void = { ItemWindows.open($0) }

    /// Opens `opened` in a window of its own, brought forward when it has one.
    func openInWindow(_ opened: Opened) {
        openWindow(WindowTarget(opened))
    }

    /// What Open in New Window acts on: what's open in the window in front, or else the one row
    /// selected.
    var openableInWindow: Opened? {
        if let shown = activeWindow.root ?? activeWindow.opened.last { return shown }
        guard selection.count == 1, let id = selection.first else { return nil }
        return CalendarFeed.shared.event(withSelectionID: id).map(Opened.event) ?? .item(id)
    }

    /// Whether there's something to go back to from what's on top.
    var canGoBack: Bool { opened.count > (activeWindow.root == nil ? 0 : 1) }

    /// Goes back to what was open before the item or event on top, or to the list.
    func back() {
        if canGoBack { opened.removeLast() }
    }

    /// Opens the task `item` is a subtask of: on the Mac in its window; elsewhere back to it when
    /// it was open before, or in the item's place.
    func openParent(of item: Item) {
        guard let parent = item.parent, !opened.isEmpty else { return }
        open(.item(parent.id))
    }

    /// Whether the window whose path is `path` shows an item's sheets and panels: the one they
    /// were last asked for in, or the main window before any were.
    func showsItemSheets(in path: WindowState) -> Bool {
        sheetWindow.map { $0 === path } ?? (path === mainWindow)
    }

    // MARK: Saving

    /// Picks up what the Share Sheet saved while the app was in the background: sync sends it,
    /// and the lists show it.
    func readOutsideSaves() {
        cloudSync.noteLocalChanges()
        if outsideSaves.check(container) { outsideRevision += 1 }
    }

    /// Saves the main context, first keeping what's under a note a note (`NoteTree`) for the
    /// items the save changes.
    func save() {
        let items = (context.insertedModelsArray + context.changedModelsArray).compactMap { $0 as? Item }
        if !items.isEmpty { NoteTree.settle(items) }
        let touchesRaisings = (context.insertedModelsArray + context.changedModelsArray + context.deletedModelsArray).contains { $0 is Raising }
        do {
            try context.save()
            problem = nil
            if touchesRaisings { raisingsRevision += 1 }
        } catch {
            log.error("Couldn't save: \(error.localizedDescription, privacy: .public)")
            problem = "Couldn't save that change. \(error.localizedDescription)"
        }
        cloudSync.noteLocalChanges()
        refreshReview()
        updateNotifications()
    }

    /// Brings the pending notifications up to date with the store.
    func updateNotifications() {
        Notifier.shared.update(from: context)
    }

    /// What Edit ▸ Undo calls filing to `destination`: "Undo File in Someday".

}

/// A backup or restore that went wrong: what failed, as an alert's title, and why.
struct ExportProblem {
    let title: String
    let message: String

    init(_ title: String, _ message: String) {
        self.title = title
        self.message = message
    }
}
