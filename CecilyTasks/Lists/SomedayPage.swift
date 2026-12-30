import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// Ideas for some day: items and projects, grouped by area unless its Group By says otherwise,
/// headed by the area's name unless the lists are narrowed to one. Activate moves an item to Tasks
/// and makes a project active.
final class SomedayPage: ListPageController {
    private let holder = RowHolder<ListPart, String>()
    /// Someday's groups and their rows, worked out from the store outside the page.
    private let feed = ListFeed<[(ListPart, [ListRow])]>([])
    private lazy var filterBar = FilterBar(model: model, page: .someday)

    init(model: AppModel) {
        super.init(.someday, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    private static let filter = SomedayList.items

    override func start() {
        feed.start(model: model, filter: Self.filter, shown: { $0.flatMap(\.1).sources }, work: Self.groups)
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func rowBudgets() -> RowBudgets? { page.rowBudgets(groupedBy: model.somedayGrouping) }

    override func makeStrip() -> NSView? {
        StripView(content: filterBar)
    }

    override func didRender() {
        filterBar.show()
    }

    override func content() -> Content {
        let model = model
        let groups = holder.rows(feed.rows, hold: model.hold, key: \.id).filter { !$0.1.isEmpty }
        var content = Content(
            sections: groups.map { part, rows in
                ItemTableSection(id: part.id, header: part.header, rows: rows, dropGroup: part.dropGroup)
            },
            values: feed.values, items: groups.flatMap { $0.1.map(\.item) }, arrangeable: groups.map(\.1),
            tableMenu: { chosen in
                [.button("Activate", key: KeyCommand.toActions) { model.activate(chosen) }] + RowMenuItem.doneAndTrash(chosen, model: model)
            }, showsStrip: true)
        if feed.isLoaded, groups.isEmpty {
            content.empty = model.actionsFilter.isEmpty ? EmptyPage(.someday, on: model.today, symbol: Page.someday.symbol) : .filtered(model)
        }
        return content
    }

    /// Someday's groups, each with its rows: by area, an item in its task's when it has none of
    /// its own, or as Tasks is grouped.
    private static func groups(_ items: [Item], model: AppModel) -> [(ListPart, [ListRow])] {
        let subtasks = model.subtaskRows(standsAlone: false)
        let rows = { (items: [Item]) in model.listRows(items, subtasks: subtasks, filtered: true) }
        guard model.somedayGrouping == .area else {
            let shown = SomedayList.shown(items, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden)
            return ListPart.parts(ActionsList.grouped(shown, by: model.somedayGrouping), narrowedToArea: model.area != nil, rows: rows)
        }
        return SomedayList.groups(items, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden).map { group in
            let header = model.area == nil ? ItemTableHeader(group.area.map { $0.displayName } ?? Area.noneName) : nil
            return (ListPart(id: group.id, header: header, dropGroup: group.dropGroup), rows(group.items))
        }
    }
}
