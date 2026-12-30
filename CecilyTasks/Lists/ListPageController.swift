import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// A list page of the main window in AppKit: an item table below the toolbar, with the page's
/// empty screen (`EmptyPageView`) over it when there's one. A page gives what it shows in `content()`, which is
/// worked out again whenever anything observable it read changes. The page keeps the window's
/// subtitle (the area the lists are narrowed to, the filters and the page's own words), gives the
/// Item menu the rows it can arrange, and when rows leave the list, selects the row after them
/// (`AppModel.keptSelection(before:now:)`).
class ListPageController: NSViewController, RowEditor {
    /// What a page shows: its table's parts and what each item's row shows, the items and events
    /// among them in the order they're shown, the rows the Item menu can move, by part, its own
    /// commands in the table's menu, and the empty screen when the page has one to show.
    struct Content {
        var sections: [ItemTableSection] = []
        var values: [UUID: RowValue] = [:]
        var items: [Item] = []
        var events: [CalendarEvent] = []
        /// The rows' selection IDs in the order they're shown, when it isn't the events and then
        /// the items.
        var order: [UUID]?
        var arrangeable: [[ListRow]] = []
        /// Whether the rows can be put in order by hand, which a list sorted otherwise can't.
        var reorders = true
        /// Whether the table's menu has Move To, which a list that files its items in its own
        /// commands doesn't.
        var movesTo = true
        var tableMenu: (([Item]) -> [RowMenuItem])?
        /// Whether rows can be dragged out of the table and into it.
        var drags = true
        var empty: EmptyPage?
        /// Whether the page's strip (`makeStrip()`) shows above the table.
        var showsStrip = false
        /// The page's own words at the end of the window's subtitle.
        var subtitle = ""
    }

    let model: AppModel
    let page: Page
    let table = ItemTableController()
    private let emptyScreen = EmptyPageView()
    private var strip: NSView?
    private var belowStrip: NSLayoutConstraint?
    private var belowToolbar: NSLayoutConstraint?
    private var subtitle = ""
    /// The rows' selection IDs as last shown, in order.
    private var rowIDs: [UUID]?

    init(_ page: Page, model: AppModel) {
        self.model = model
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// What the page shows now.
    func content() -> Content { Content() }

    /// Starts what works out the page's rows, once, before the page is first drawn.
    func start() {}

    /// Called each time the page has been drawn, outside what `content()` watches.
    func didRender() {}

    /// The details the page's rows show.
    func rowBudgets() -> RowBudgets? { page.rowBudgets() }

    /// The page's strip above its table, as tall as it asks to be and as wide as the page, if it
    /// has one.
    func makeStrip() -> NSView? { nil }

    /// What's in the strip, when it lines up with the table's rows.
    private var rowAligned: RowAligned? { (strip as? StripView)?.content as? RowAligned }

    override func loadView() {
        let view = NSView()
        let scroll = table.scrollView
        for part in [scroll, emptyScreen] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let belowToolbar = scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        if let strip = makeStrip() {
            strip.translatesAutoresizingMaskIntoConstraints = false
            strip.setContentHuggingPriority(.defaultLow, for: .horizontal)
            strip.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.addSubview(strip, positioned: .below, relativeTo: emptyScreen)
            NSLayoutConstraint.activate([
                strip.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                strip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            belowStrip = scroll.topAnchor.constraint(equalTo: strip.bottomAnchor)
            self.strip = strip
            rowAligned?.rowInsets.rowEdges = { [weak self] in self?.table.rowEdges }
        }
        self.belowToolbar = belowToolbar
        NSLayoutConstraint.activate([
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyScreen.topAnchor.constraint(equalTo: scroll.topAnchor),
            emptyScreen.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            emptyScreen.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            emptyScreen.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
        ])
        self.view = view
        start()
        render()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        model.mainWindow.rowEditor = self
        appeared(in: view.window)
        view.window?.subtitle = subtitle
    }

    func edit(_ request: DetailRequest, of items: [Item]) { table.edit(request, of: items) }

    /// Tells the page's feeds the window it's in, for them to catch up whenever it's in front.
    func appeared(in window: NSWindow?) {}

    /// Draws the page as `content()` has it, and again whenever what that read changes.
    private func render() {
        let model = model
        let (content, selection, subtitle) = withObservationTracking {
            let content = self.content()
            return (content, model.selection, model.listSubtitle(content.subtitle, filtered: page.isFiltered))
        } onChange: { [weak self] in
            Task { @MainActor in self?.render() }
        }
        let ids = content.order ?? content.events.map(\.selectionID) + content.items.map(\.id)
        let actions = ItemTableActions.forRows(
            content.items, events: content.events, order: ids, selection: Binding(get: { model.selection }, set: { model.selection = $0 }),
            model: model, listCommands: content.tableMenu, movesTo: content.movesTo,
            arrow: { model.stepDays($0, modifiers: $1) })
        table.update(
            ItemTableList(
                model: model, sections: content.sections, values: content.values, selection: selection, select: { model.selection = $0 },
                actions: actions, pageBudgets: rowBudgets(), drags: content.drags))
        if let strip {
            strip.isHidden = !content.showsStrip
            belowToolbar?.isActive = !content.showsStrip
            belowStrip?.isActive = content.showsStrip
        } else {
            belowToolbar?.isActive = true
        }
        rowAligned?.rowInsets.updateSoon()
        if let empty = content.empty {
            emptyScreen.show(empty)
            emptyScreen.isHidden = false
        } else {
            emptyScreen.isHidden = true
        }
        self.subtitle = subtitle
        view.window?.subtitle = subtitle
        model.mainWindow.reordersRows = content.reorders
        if model.mainWindow.arrangeableRows != content.arrangeable { model.mainWindow.arrangeableRows = content.arrangeable }
        if let before = rowIDs, before != ids {
            let kept = model.keptSelection(before: before, now: ids)
            if kept != model.selection { model.selection = kept }
        }
        rowIDs = ids
        didRender()
    }
}
