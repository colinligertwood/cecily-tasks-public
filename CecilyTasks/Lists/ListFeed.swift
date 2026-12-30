import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI
import TasksCore

/// A list's rows, worked out outside its view from a query of the store, so the view reads no
/// item itself. It works them out again whenever what it read changes, and gives them to the
/// view while the view's window is in front; while another of the app's windows is, it waits,
/// and catches up once the view's window is in front again.
@MainActor
@Observable
final class ListFeed<Rows> {
    /// The rows, as of the last time they were given to the view.
    private(set) var rows: Rows
    /// What each item's row shows, by item, as of the same time.
    private(set) var values: [UUID: RowValue] = [:]
    /// Whether the rows have been worked out yet.
    private(set) var isLoaded = false

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var observer: ResultsObserver<Item, Never>?
    @ObservationIgnored private var descriptor = FetchDescriptor<Item>()
    @ObservationIgnored private var work: ([Item], AppModel) -> Rows = { _, _ in fatalError("Not started") }
    @ObservationIgnored private var shown: (Rows) -> [RowSource] = { _ in [] }
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var windowObservers: [NSObjectProtocol] = []
    /// Whether something it read has changed while the view's window was behind another.
    @ObservationIgnored private var isOutOfDate = false

    /// A feed whose rows are `empty` until it's started.
    init(_ empty: Rows) {
        rows = empty
    }

    /// Starts working out the rows with `work`, from the items in `model`'s store that `filter`
    /// matches, in `sort`'s order, and what each of the item rows `shown` picks out of them shows.
    func start(
        model: AppModel, filter: Predicate<Item>, sort: [SortDescriptor<Item>] = [], shown: @escaping (Rows) -> [RowSource],
        work: @escaping ([Item], AppModel) -> Rows
    ) {
        guard self.model == nil else { return }
        self.model = model
        self.work = work
        self.shown = shown
        descriptor = FetchDescriptor(predicate: filter, sortBy: sort)
        observer = try? ResultsObserver(filterBy: filter, sortBy: sort, modelContext: model.context)
        refresh()
    }

    isolated deinit {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Works the rows out again, for a change to something it doesn't watch, such as a setting
    /// kept in the app's defaults; behind another window, once the view's window is in front.
    func reload() {
        guard model != nil else { return }
        if InFront.isBehind(window) {
            isOutOfDate = true
        } else {
            refresh()
        }
    }

    /// Takes the window the view is in, and catches up whenever it becomes key.
    func show(in window: NSWindow?) {
        guard window !== self.window else { return }
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        self.window = window
        windowObservers = window.map { InFront.whenInFront($0) { [weak self] in self?.catchUp() } } ?? []
    }

    /// Works the rows out again, watching what that reads, and gives them to the view.
    private func refresh() {
        guard let model, let observer else { return }
        isOutOfDate = false
        let worked = withObservationTracking {
            // The observer says when something changes. It can still hold an item just deleted,
            // and reading one stops the app, so the items come from the store.
            _ = observer.results.count
            _ = model.raisingsRevision
            _ = model.cloudSync.revision
            let items = (try? model.context.fetch(descriptor)) ?? []
            let rows = work(items, model)
            return (rows, RowSource.values(of: shown(rows), model: model))
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
        rows = worked.0
        values = worked.1
        isLoaded = true
        #if DEBUG
            FeedCounts.given += 1
        #endif
    }

    private func changed() {
        if InFront.isBehind(window) {
            isOutOfDate = true
        } else {
            refresh()
        }
    }

    private func catchUp() {
        guard isOutOfDate, !InFront.isBehind(window) else { return }
        refresh()
    }
}

/// An item's row as a list shows it, with how long it's been there or the part of its notes
/// that matched, where the list shows them. In a meeting's To Raise list, `listMeeting` is the
/// meeting and `raised` whether it's been raised there.
struct RowSource {
    let row: ListRow
    var age: String?
    var excerpt: String?
    var listMeeting: UUID?
    var raised: Bool?
    /// The Overview column a tile is in, whose details it shows as the column has them.
    var tile: OverviewColumn?

    /// Each row's value, by its item, the first where an item shows more than once.
    static func values(of sources: [RowSource], model: AppModel) -> [UUID: RowValue] {
        let today = model.today
        let showsHidden = model.showsHidden
        let narrowed = model.area != nil
        return Dictionary(
            sources.map { source in
                let row = source.row
                return (
                    row.id,
                    RowValue(
                        ItemDetails(showing: row.item, today: today, listMeeting: source.listMeeting),
                        above: row.under.map { ItemDetails(showing: $0, today: today) },
                        isSubItem: row.isSubItem, depth: row.depth, isDimmed: row.isDimmed, age: source.age, excerpt: source.excerpt,
                        raised: source.raised, showsHidden: showsHidden, narrowedToArea: narrowed, tile: source.tile)
                )
            }, uniquingKeysWith: { first, _ in first })
    }
}

extension [ListRow] {
    /// The rows as sources of their values.
    var sources: [RowSource] { map { RowSource(row: $0) } }
}

#if DEBUG
    /// How many times the lists' feeds have given their views new rows, for tests.
    @MainActor
    enum FeedCounts {
        static var given = 0
    }
#endif

extension View {
    /// Tells `feed` the window this view is in, and calls `start` when the view appears.
    func feeding<Rows>(_ feed: ListFeed<Rows>, start: @escaping () -> Void) -> some View {
        background(WindowReader { feed.show(in: $0) }).onAppear(perform: start)
    }
}
