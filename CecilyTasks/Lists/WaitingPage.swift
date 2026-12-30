import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// What other people are doing: grouped by who it's waiting for, soonest follow-up first. Each can be
/// received, nudged with a follow-up action, or taken back. Its order is the follow-ups', so rows can't
/// be put in order by hand, only dropped on another to go under it.
final class WaitingPage: ListPageController {
    private let holder = RowHolder<WaitingGroup, String>()
    /// Waiting's groups and their rows, worked out from the store outside the page.
    private let feed = ListFeed<[(WaitingGroup, [ListRow])]>([])

    init(model: AppModel) {
        super.init(.waiting, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// The table's menu: Received, Nudge, Take Back and Move to Trash, then Move To.
    static func tableMenu(_ model: AppModel) -> ([Item]) -> [RowMenuItem] {
        { [model] chosen in
            [
                .button(chosen.allSatisfy { $0.status == .done } ? "Not Received" : "Received", key: KeyCommand.done) {
                    model.toggleDone(chosen)
                },
                .button("Nudge") { model.nudge(chosen) },
                .button("Take Back") { model.takeBack(chosen) },
                .separator,
                .moveToTrash(chosen, model: model),
            ]
        }
    }

    private static let filter = WaitingList.items

    override func start() {
        feed.start(model: model, filter: Self.filter, shown: { $0.flatMap(\.1).sources }, work: Self.groups)
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func content() -> Content {
        let sections = holder.rows(feed.rows, hold: model.hold, key: \.id).filter { !$0.1.isEmpty }
        var content = Content(
            sections: sections.map { group, rows in
                ItemTableSection(id: group.id, header: ItemTableHeader(group.person), rows: rows, dropsBetween: false)
            },
            values: feed.values, items: sections.flatMap { $0.1.map(\.item) }, arrangeable: sections.map(\.1), reorders: false,
            tableMenu: Self.tableMenu(model))
        if feed.isLoaded, sections.isEmpty {
            content.empty = EmptyPage(.waiting, on: model.today, symbol: Page.waiting.symbol)
        }
        return content
    }

    /// Waiting's groups, by who it's waiting for, each with its rows.
    private static func groups(_ items: [Item], model: AppModel) -> [(WaitingGroup, [ListRow])] {
        let subtasks = model.subtaskRows(standsAlone: true)
        return WaitingList.groups(items, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden).map {
            ($0, model.listRows($0.items, subtasks: subtasks))
        }
    }
}
