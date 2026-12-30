import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// Everything captured and not yet decided, by when it came in (Today, Yesterday, This Week,
/// Earlier, each headed) unless its Group By says otherwise, each in
/// its order, with what's been done today struck through. The selected rows, or the one clicked,
/// can be filed from the context menu.
final class InboxPage: ListPageController {
    private let holder = RowHolder<ListPart, String>()
    /// The Inbox's rows by its grouping, worked out from the store outside the page.
    private let feed = ListFeed(InboxRows())
    private lazy var filterBar = FilterBar(model: model, page: .inbox)
    /// How many open items the Inbox had when it was last drawn.
    private var openCount: Int?
    /// When the Inbox last had nothing left to decide, kept on this device.
    private static let emptiedKey = "inbox-emptied"

    init(model: AppModel) {
        super.init(.inbox, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// The table's menu: the lists an item can be filed in, then Move to Trash.
    static func tableMenu(_ model: AppModel) -> ([Item]) -> [RowMenuItem] {
        { [model] items in
            [
                .button("Tasks", key: KeyCommand.toActions) { model.file(items, ClarifyOutcome(.action)) },
                .button(Bucket.waiting.moveToTitle(for: items), key: KeyCommand.toWaiting) { model.perform(.move(.waiting), items) },
                .button("Someday", key: KeyCommand.toSomeday) { model.file(items, ClarifyOutcome(.someday)) },
                .button("Notes", key: KeyCommand.toReference) { model.file(items, ClarifyOutcome(.reference)) },
                .separator,
                .moveToTrash(items, model: model),
            ]
        }
    }

    override func start() {
        feed.start(model: model, filter: InboxRows.filter, sort: InboxRows.sort, shown: { $0.parts.flatMap(\.1).sources }, work: InboxRows.init)
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func rowBudgets() -> RowBudgets? { page.rowBudgets(groupedBy: model.inboxGrouping) }

    override func makeStrip() -> NSView? {
        StripView(content: filterBar)
    }

    override func didRender() {
        filterBar.show()
    }

    override func content() -> Content {
        let rows = feed.rows
        noteEmptied(rows.openCount)
        let groups = holder.rows(rows.parts, hold: model.hold, key: \.id).filter { !$0.1.isEmpty }
        var content = Content(
            sections: groups.map { part, rows in
                ItemTableSection(id: part.id, header: part.header, rows: rows, dropGroup: part.dropGroup)
            },
            values: feed.values, items: groups.flatMap { $0.1.map(\.item) }, arrangeable: groups.map(\.1), movesTo: false,
            tableMenu: Self.tableMenu(model), showsStrip: true)
        if !feed.isLoaded {
            return content
        }
        if !rows.hasShown {
            let model = model
            content.empty = EmptyPage(
                EmptyScreen.inbox.words(on: model.today).title, symbol: Page.inbox.symbol, line: emptiedDescription,
                button: ("New Item", { model.newItem() }))
        } else if groups.isEmpty {
            content.empty = model.actionsFilter.isEmpty ? EmptyPage(.inboxArea, on: model.today, symbol: Page.inbox.symbol) : .filtered(model)
        }
        return content
    }

    /// Keeps when the Inbox was emptied, once its last open item has gone.
    private func noteEmptied(_ count: Int) {
        if let before = openCount, before > 0, count == 0 {
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.emptiedKey)
        }
        openCount = count
    }

    /// When the Inbox was last emptied, or what it's for when it never has been.
    private var emptiedDescription: String {
        let emptiedAt = UserDefaults.standard.double(forKey: Self.emptiedKey)
        return InboxList.emptiedLine(
            at: emptiedAt > 0 ? Date(timeIntervalSince1970: emptiedAt) : nil, today: model.today, now: .now, boundary: model.boundary, in: .current)
    }

}

/// What the Inbox shows of its items: its rows by when the row at the top of each came in,
/// newest first (`InboxList.Period`), or grouped as Tasks is, those at the top in the area the
/// lists are narrowed to.
struct InboxRows {
    static let filter = InboxList.items
    static let sort = [SortDescriptor(\Item.createdAt, order: .reverse)]

    var parts: [(ListPart, [ListRow])] = []
    /// How many open items there are to decide in the whole Inbox, whatever the area.
    var openCount = 0
    /// Whether anything in the whole Inbox is shown, whatever the area.
    var hasShown = false

    init() {}

    init(_ inbox: [Item], model: AppModel) {
        let shown = inbox.filter { $0.isListed(today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden) }
        openCount = shown.count { $0.status == .open }
        hasShown = !shown.isEmpty
        let subtasks = model.subtaskRows(standsAlone: true)
        if let grouping = model.inboxGrouping {
            parts = ListPart.parts(
                ActionsList.grouped(shown.sorted(by: Item.inListOrder), by: grouping), narrowedToArea: model.area != nil,
                rows: { model.listRows($0, subtasks: subtasks, filtered: true) })
            return
        }
        let rows = model.listRows(shown.sorted(by: Item.inListOrder), subtasks: subtasks, filtered: true)
        parts = InboxList.byPeriod(rows, today: model.today, boundary: model.boundary, in: .current).map { period, rows in
            (ListPart(id: period.id, header: ItemTableHeader(period.name), dropGroup: DropGroup(id: "inbox-\(period.id)", headings: [])), rows)
        }
    }
}
