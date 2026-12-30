import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI
import TasksCore

/// A journal's rows, worked out outside its view from the store: a day's, or several days',
/// each under its name, an item's, with its title, or every day's lines with a filter's words, under
/// each day's name. It works them out again whenever the journal's
/// entries or days change, and gives them to the view, while the view's window is in front
/// (`JournalWatch`).
@MainActor
@Observable
final class JournalFeed {
    /// The journal the rows are of, once they've been worked out.
    private(set) var kind: JournalKind?
    private(set) var rows: [JournalRow] = []
    /// Whether there's nothing in the journal.
    private(set) var isEmpty = true
    /// For an item's journal, its title, or the one it last had when it's been deleted.
    private(set) var title = ""
    /// For an item's journal, whether the item is still in the store.
    private(set) var hasItem = false

    @ObservationIgnored private var wanted: JournalKind?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let watch = JournalWatch()

    /// Works out `kind`'s journal from `model`'s store, and goes on doing so as it changes.
    func show(_ kind: JournalKind, model: AppModel) {
        guard kind != wanted || model !== self.model else { return }
        wanted = kind
        self.model = model
        let entries: Predicate<JournalEntry>
        let records: Predicate<ItemDay>
        switch kind {
        case .days(let days):
            let (first, last, none) = (days.first.storedDate, days.last.storedDate, Date.distantPast)
            entries = #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last }
            records = #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last }
        case .item(let id):
            let item: UUID? = id
            entries = #Predicate { $0.itemID == item || $0.taskID == item }
            records = #Predicate { $0.itemID == item }
        case .words:
            entries = #Predicate { _ in true }
            records = #Predicate { _ in true }
        }
        watch.start(model: model, entries: entries, records: records) { [weak self] in self?.work(kind, model: $0) }
    }

    /// Takes the window the view is in.
    func show(in window: NSWindow?) { watch.show(in: window) }

    private func work(_ kind: JournalKind, model: AppModel) {
        let context = model.context
        switch kind {
        case .days(let days):
            let found = (try? Journal.days(days, in: context)) ?? []
            set(\.rows, days.isOneDay ? found.flatMap { JournalRow.rows($0.lines, history: $0.history, kind: kind) } : JournalRow.rows(of: found))
        case .words(let query):
            let found = (try? Journal.matching(query, in: context, indexed: model.indexedJournal(query))) ?? []
            set(\.rows, JournalRow.rows(of: found))
        case .item(let id):
            let item: UUID? = id
            let entries = (try? context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.itemID == item || $0.taskID == item }))) ?? []
            let history = (try? context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { $0.itemID == item }))) ?? []
            let lines = Journal.item(id, entries: entries, history: history)
            let found = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
            set(\.hasItem, found != nil)
            set(\.title, found?.title ?? lines.last(where: { $0.itemID == id })?.title ?? "")
            set(\.rows, JournalRow.rows(lines, history: history, kind: kind))
        }
        set(\.isEmpty, rows.isEmpty)
        set(\.kind, kind)
    }

    /// Sets the value at `path` when it's changed, so views that read it update only then.
    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<JournalFeed, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }
}

extension View {
    /// Has `feed` work out `kind`'s journal, and tells it the window this view is in.
    func feeding(_ feed: JournalFeed, _ kind: JournalKind, model: AppModel) -> some View {
        background(WindowReader { feed.show(in: $0) })
            .onAppear { feed.show(kind, model: model) }
            .onChange(of: kind) { feed.show(kind, model: model) }
    }
}
