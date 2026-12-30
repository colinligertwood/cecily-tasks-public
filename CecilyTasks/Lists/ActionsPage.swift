import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// What can be done now: the tasks in Tasks today, grouped by context unless its Group By says
/// otherwise, with their subtasks under them when the lists show subtasks, and narrowed by its
/// filters and the area filter. Each task is in every one of its contexts. In the weekly review,
/// those not changed in two weeks, the one changed longest ago first, each with how long it's
/// been.
final class ActionsPage: ListPageController {
    private let holder = RowHolder<ListGroup, String>()
    private let unchangedHolder = RowHolder<String, String>()
    /// The groups and their rows, and those unchanged in two weeks, worked out from the store
    /// outside the page.
    private let feed = ListFeed(ActionsRows())
    private lazy var filterBar = FilterBar(model: model, page: .actions)

    init(model: AppModel) {
        super.init(.actions, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override func start() {
        let model = model
        feed.start(
            model: model, filter: ActionsRows.filter,
            shown: { model.isReviewing ? $0.unchangedShown : $0.groups.flatMap(\.1).sources }, work: { ActionsRows($0, model: $1) })
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func rowBudgets() -> RowBudgets? { page.rowBudgets(groupedBy: model.actionsGrouping) }

    override func makeStrip() -> NSView? {
        StripView(content: filterBar)
    }

    override func didRender() {
        filterBar.show()
    }

    override func content() -> Content {
        model.isReviewing ? unchanged() : grouped()
    }

    private func grouped() -> Content {
        let model = model
        let groups = holder.rows(feed.rows.groups, hold: model.hold, key: \.id).filter { !$0.1.isEmpty }
        var content = Content(
            sections: groups.map { group, rows in
                ItemTableSection(
                    id: group.id, header: ActionsGroupHeading.tableHeader(group.heading, narrowedToArea: model.area != nil), rows: rows,
                    dropGroup: group.dropGroup)
            },
            values: feed.values, items: groups.flatMap { $0.1.map(\.item) }, arrangeable: groups.map(\.1), showsStrip: true)
        if feed.isLoaded, groups.isEmpty {
            if model.actionsFilter.isEmpty {
                content.empty = EmptyPage(.actions, on: model.today, symbol: Page.actions.symbol)
            } else {
                content.empty = .filtered(model)
            }
        }
        return content
    }

    private func unchanged() -> Content {
        let ages = feed.rows.ages
        let rows = unchangedHolder.rows([("unchanged", feed.rows.unchanged.map { ListRow(item: $0) })], hold: model.hold, key: \.self)
            .flatMap(\.1)
        var content = Content(
            sections: [ItemTableSection(id: "unchanged", rows: rows) { ItemRowContent(item: $0.item, age: ages[$0.item.id]) }],
            values: feed.values, items: rows.map(\.item), drags: false, subtitle: "Unchanged in 2 weeks, oldest first")
        if feed.isLoaded, rows.isEmpty {
            content.empty = EmptyPage(.reviewUnchanged, on: model.today, symbol: Page.actions.symbol)
        }
        return content
    }
}

/// What Tasks shows of its items: its groups, by the grouping in the View menu and narrowed by
/// its filters, each with its rows; and, for the weekly review, those unchanged in two weeks.
struct ActionsRows {
    static let filter = ActionsList.items

    var groups: [(ListGroup, [ListRow])] = []
    var unchanged: [Item] = []
    /// How long each unchanged action has gone unchanged (`ActionsList.unchangedAge(days:)`).
    var ages: [UUID: String] = [:]

    /// The unchanged actions' rows, with their ages.
    var unchangedShown: [RowSource] { unchanged.map { RowSource(row: ListRow(item: $0), age: ages[$0.id]) } }

    init() {}

    init(_ actions: [Item], model: AppModel) {
        let grouping = model.actionsGrouping
        let area = model.area
        let found = ActionsList.groups(
            actions, by: grouping, filter: model.actionsFilter, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden,
            withSubtasks: model.showsSubtasks, keeping: model.keptWhileHeld)
        var subtasks = model.actionsFilter.subtaskRows(
            nests: model.showsSubtasks, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden)
        subtasks.opensTask = model.taskOpening
        groups = found.map { ($0, ListRow.rows($0.items, subtasks: subtasks) { $0.isIn(area: area) }) }
        unchanged = ActionsList.unchanged(
            actions, today: model.today, boundary: model.boundary, in: .current, doneSince: model.doneSince, showsHidden: model.showsHidden
        )
        .filter { $0.isIn(area: area) }
        for item in unchanged {
            let days = ActionsList.daysUnchanged(item, today: model.today, boundary: model.boundary, in: .current)
            ages[item.id] = ActionsList.unchangedAge(days: days)
        }
    }
}

/// A group's heading: the context, project or area's name, or who the items are for, or what the
/// items have none of.
enum ActionsGroupHeading {
    /// The heading in the table; none for the group of every task, nor for an area's group while
    /// the lists are narrowed to it.
    static func tableHeader(_ heading: ListGroup.Heading, narrowedToArea: Bool) -> ItemTableHeader? {
        switch heading {
        case .area where narrowedToArea, .noArea where narrowedToArea: nil
        default: heading.title.map { ItemTableHeader($0) }
        }
    }
}

extension ActionsGrouping {
    /// Where Tasks' grouping is kept in the app's defaults.
    static let key = "actions-grouping"

    var name: String {
        switch self {
        case .context: "By Context"
        case .project: "By Task"
        case .area: "By Area"
        case .person: "By Person"
        case .none: "All Together"
        }
    }
}
