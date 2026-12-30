import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// What's been moved to the Trash, most recently trashed first, with each task's subtasks under
/// it, grouped by when each was trashed or by the list it came from (its bar's Group By,
/// `AppModel.trashGrouping`), each part headed. Put Back returns an item to its list; Empty Trash, from the app menu, deletes everything in
/// it after asking, in a sheet over the window. Each item is deleted 30 days after it was trashed.
/// A filter field across its top narrows it to the items with the words typed in them or in an
/// item under them (`FilterBar`, `ItemSearch.matches(_:words:)`).
final class TrashPage: ListPageController {
    /// The Trash's rows, worked out from the store outside the page.
    private let feed = ListFeed<[(ListPart, [ListRow])]>([])
    /// Whether the model asked to empty the Trash when the page was last drawn.
    private lazy var filterBar = FilterBar(model: model, page: .trash)

    init(model: AppModel) {
        super.init(.trash, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override func start() {
        feed.start(
            model: model, filter: #Predicate<Item> { _ in true }, shown: { $0.flatMap(\.1).sources },
            work: { items, model in
                let words = model.listWords[.trash] ?? ""
                let indexed = model.indexed(words, in: .own)
                let shown = TrashList.items(items).filter {
                    $0.isIn(area: model.area) && ItemSearch.matches(Self.top(of: $0), words: words, indexed: indexed)
                }
                let subtasks = model.subtaskRows(standsAlone: true)
                let groups = TrashList.groups(shown, by: model.trashGrouping, today: model.today, boundary: model.boundary, in: .current)
                return groups.compactMap { group in
                    let rows = ListRow.rows(group.items, subtasks: subtasks)
                    guard !rows.isEmpty else { return nil }
                    return (ListPart(id: group.id, header: ItemTableHeader(group.name), dropGroup: nil), rows)
                }
            })
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func content() -> Content {
        let model = model
        let parts = feed.rows
        let rows = parts.flatMap(\.1)
        var content = Content(
            sections: parts.map { part, rows in ItemTableSection(id: part.id, header: part.header, rows: rows) }, values: feed.values,
            items: rows.map(\.item),
            tableMenu: { chosen in
                let trashed = chosen.filter(\.isTrashed)
                guard let item = trashed.first else { return [] }
                let title = trashed.count == 1 ? "Put Back in \(TrashList.destination(of: item).listName)" : "Put Back"
                return [.button(title) { model.putBack(trashed) }]
            }, drags: false, showsStrip: true)
        if feed.isLoaded, rows.isEmpty {
            content.empty =
                (model.listWords[.trash] ?? "").isEmpty
                ? EmptyPage(.trash, on: model.today, symbol: Page.trash.symbol) : .filtered(model, words: .trash)
        }
        return content
    }

    override func makeStrip() -> NSView? {
        StripView(content: filterBar)
    }

    override func didRender() {
        filterBar.show()
    }

    /// The trashed item at the top of those `item` is under in the Trash, or `item`.
    private static func top(of item: Item) -> Item {
        var top = item
        while let parent = top.parent, parent.isTrashed { top = parent }
        return top
    }

    /// Asks whether to empty the Trash, in a sheet over the main window, and empties it when
    /// that's the answer.
    static func askToEmpty(_ model: AppModel) {
        guard let window = MainWindow.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Empty the Trash?"
        alert.informativeText = "Everything in it will be deleted. This can't be undone."
        let empty = alert.addButton(withTitle: "Empty Trash")
        empty.hasDestructiveAction = true
        alert.addButton(withTitle: SheetWords.dont("Empty Trash")).keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { model.emptyTrash() }
        }
    }
}
