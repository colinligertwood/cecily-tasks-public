import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// What the search field finds: items whose titles, notes or attachments' names have its words,
/// grouped by list, in the area chosen and narrowed by the filter menu, and, while the filter menu
/// narrows nothing, first the calendar events whose titles have them, each repeating event at its
/// next occurrence. Rows are the lists' own, with the notes where they match, each showing the
/// details its own list shows.
final class SearchPage: ListPageController {
    /// What's found, by list, worked out from the store outside the page.
    private let feed = ListFeed<[ItemSearch.Group]>([])

    init(model: AppModel) {
        super.init(model.page, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override func start() {
        feed.start(
            model: model, filter: #Predicate<Item> { _ in true },
            shown: { $0.flatMap { $0.results.map { RowSource(row: ListRow(item: $0.item), excerpt: $0.excerpt) } } },
            work: { items, model in
                let area = model.area
                let shown = { (item: Item) in item.isIn(area: area) }
                return ItemSearch.results(
                    items, query: model.searchText, filter: model.searchFilter, journals: model.writtenJournals,
                    indexed: model.indexedExcerpts(model.searchText), keeping: shown)
            })
    }

    override func appeared(in window: NSWindow?) {
        feed.show(in: window)
    }

    override func rowBudgets() -> RowBudgets? { .byList }

    override func content() -> Content {
        let groups = feed.rows
        let events = model.searchFilter.isOn ? [] : ItemSearch.events(CalendarFeed.shared.ahead, query: model.searchText, now: .now)
        let calendar =
            events.isEmpty
            ? []
            : [
                ItemTableSection(
                    id: "calendar", header: ItemTableHeader(AgendaEvents.heading),
                    entries: events.map { ItemTableEntry(id: $0.selectionID, row: .event($0)) }, dropsBetween: false)
            ]
        let found = groups.map { group in
            ItemTableSection(
                id: group.bucket.rawValue, header: ItemTableHeader(group.bucket.listName),
                entries: group.results.map {
                    ItemTableEntry(row: ListRow(item: $0.item), content: ItemRowContent(item: $0.item, excerpt: $0.excerpt))
                })
        }
        var content = Content(
            sections: calendar + found, values: feed.values, items: groups.flatMap { $0.results.map(\.item) }, events: events, drags: false)
        if feed.isLoaded, groups.isEmpty, events.isEmpty {
            content.empty = EmptyPage(model.isSearchEmpty ? .search : .searchNothing, on: model.today, symbol: "magnifyingglass")
        }
        return content
    }
}
