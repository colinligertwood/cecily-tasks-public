import Foundation
import SwiftData
import TasksCore

/// The person's store, in the App Group container that the share extension adds to, with its
/// sync, the day it is and its search index.
@MainActor
final class PhoneStore {
    static let shared = PhoneStore()

    struct Opened {
        let container: ModelContainer
        let cloudSync: CloudSync
        let day: TasksDay
        let badge: IconBadge
        let history: HistoryRecording
        let search: PhoneSearchIndex?
    }

    let opened: Result<Opened, Error>

    private init() {
        opened = Result {
            let folder = StoreFolder.shared ?? URL.applicationSupportDirectory.appending(path: StoreFolder.name, directoryHint: .isDirectory)
            let container = try TasksSchema.open(in: folder)
            let day = TasksDay(context: container.mainContext)
            return Opened(
                container: container, cloudSync: CloudSync(container: container, folder: folder), day: day,
                badge: IconBadge(container: container, day: day), history: HistoryRecording(container: container),
                search: PhoneSearchIndex(at: folder.appending(path: PhoneSearchIndex.fileName), container: container))
        }
    }

    /// Adds each line of `text` to the Inbox, reading the details it names, and saves them.
    /// How many it added.
    @discardableResult
    func capture(_ text: String, source: ItemSource) throws -> Int {
        let store = try opened.get()
        let context = store.container.mainContext
        let items = Capture.add(text, source: source, today: store.day.today, in: context)
        guard !items.isEmpty else { return 0 }
        try context.save()
        return items.count
    }
}

/// The store's search index, beside it in its folder, kept current by `SearchIndexing`, with a
/// revision that goes up each time it has caught up with the store, for search to work its
/// results out again.
@MainActor
@Observable
final class PhoneSearchIndex {
    /// The index's file, beside the store, as on the Mac.
    static let fileName = "Search.sqlite"

    let index: SearchIndex
    private(set) var revision = 0
    @ObservationIgnored private var indexing: SearchIndexing?

    /// The index in `url`, for `container`'s store; nil when it can't be opened, and search reads
    /// every item.
    init?(at url: URL, container: ModelContainer) {
        guard let index = try? SearchIndex(at: url) else { return nil }
        self.index = index
        indexing = SearchIndexing(index: index, container: container) { [weak self] in self?.revision += 1 }
    }

    /// The items with every word of `query`, each with the words around where they're found, as
    /// `ItemSearch.results` takes them; nil while the index isn't ready.
    func excerpts(withWords query: String) -> [UUID: String]? {
        index.excerpts(withWords: query)
    }
}
