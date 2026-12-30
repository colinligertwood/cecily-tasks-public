import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// Notes kept, grouped by area, then by project; with `showsMeetings`, the meetings instead,
/// grouped the same way. A filter field across its top narrows it to the notes with the words
/// typed in them or in a note under them (`FilterBar`, `ItemSearch.matches(_:words:)`).
final class ReferencePage: ListPageController {
    private let showsMeetings: Bool
    private let holder = RowHolder<ReferenceGroup, String>()
    /// The list's groups and their rows, worked out from the store outside the page.
    private let feed = ListFeed<[(ReferenceGroup, [ListRow])]>([])
    private lazy var filterBar = FilterBar(model: model, page: page)

    init(model: AppModel, showsMeetings: Bool = false) {
        self.showsMeetings = showsMeetings
        super.init(showsMeetings ? .meetings : .reference, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    private static let filter = ReferenceList.items

    override func start() {
        let meetings = showsMeetings
        feed.start(
            model: model, filter: Self.filter, shown: { $0.flatMap(\.1).sources },
            work: { items, model in
                let words = model.listWords[meetings ? .meetings : .reference] ?? ""
                let indexed = model.indexed(words, in: .own)
                return Self.groups(
                    items.filter { ItemSearch.matches(Self.topNote(of: $0), words: words, indexed: indexed) }, meetings: meetings, model: model)
            })
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func makeStrip() -> NSView? {
        StripView(content: filterBar)
    }

    override func didRender() {
        filterBar.show()
    }

    override func content() -> Content {
        let shown = holder.rows(feed.rows, hold: model.hold, key: \.id).filter { !$0.1.isEmpty }
        let narrowed = model.area != nil
        var content = Content(
            sections: shown.enumerated().map { index, part in
                let (group, rows) = part
                let startsArea = index == 0 || shown[index - 1].0.area?.id != group.area?.id
                return ItemTableSection(
                    id: group.id, header: Self.header(group, showsArea: startsArea && !narrowed, narrowed: narrowed), rows: rows,
                    dropGroup: group.dropGroup)
            },
            values: feed.values, items: shown.flatMap { $0.1.map(\.item) }, arrangeable: shown.map(\.1), showsStrip: true)
        if feed.isLoaded, shown.isEmpty {
            content.empty =
                (model.listWords[page] ?? "").isEmpty
                ? EmptyPage(showsMeetings ? .meetings : .reference, on: model.today, symbol: page.symbol) : .filtered(model, words: page)
        }
        return content
    }

    /// The note at the top of the notes `item` is under, or `item` when it's under none.
    private static func topNote(of item: Item) -> Item {
        var top = item
        while let parent = top.parent, parent.bucket == .reference { top = parent }
        return top
    }

    /// The list's groups, each with its rows: the notes', or with `meetings` the meetings'.
    private static func groups(_ items: [Item], meetings: Bool, model: AppModel) -> [(ReferenceGroup, [ListRow])] {
        let subtasks = model.subtaskRows(standsAlone: true)
        return ReferenceList.groups(items, today: model.today, doneSince: model.doneSince, showsHidden: model.showsHidden, meetings: meetings)
            .map { ($0, model.listRows($0.items, subtasks: subtasks)) }
    }

    /// A part's heading: its area when it starts one and the lists aren't narrowed to one, and its
    /// task, under the area unless the lists are `narrowed`; none when it has neither.
    private static func header(_ group: ReferenceGroup, showsArea: Bool, narrowed: Bool) -> ItemTableHeader? {
        guard showsArea || group.project != nil else { return nil }
        var lines: [(name: String, isSub: Bool)] = []
        if showsArea { lines.append((group.area.map { $0.displayName } ?? Area.noneName, false)) }
        if let project = group.project { lines.append((project.displayTitle, !narrowed)) }
        return ItemTableHeader(lines: lines)
    }
}
