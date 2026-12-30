import Foundation
import OSLog
import SwiftData

/// Keeps a store's search index current while the app runs: worked out when it starts, then a
/// moment after each save, by any of the store's contexts, sync's included, away from the main
/// thread. `updated` runs on the main actor each time the index has caught up.
@MainActor
public final class SearchIndexing {
    public let index: SearchIndex
    private let container: ModelContainer
    private let delay: Duration
    private let updated: @MainActor () -> Void
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    private var running: Task<Void, Never>?
    /// Whether a save came in while the index was being worked out, so it's worked out again.
    private var isOutOfDate = false
    private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "search")

    public init(index: SearchIndex, container: ModelContainer, delay: Duration = .milliseconds(500), updated: @escaping @MainActor () -> Void) {
        self.index = index
        self.container = container
        self.delay = delay
        self.updated = updated
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] note in
            nonisolated(unsafe) let saved = note.object as? ModelContext
            MainActor.assumeIsolated {
                if let saved, saved.container === self?.container { self?.saved() }
            }
        }
        refresh()
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        pending?.cancel()
    }

    private func saved() {
        pending?.cancel()
        pending = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Works the index out now, in the background, unless it's already being worked out, in
    /// which case it's worked out again once that's done.
    public func refresh() {
        pending = nil
        guard running == nil else {
            isOutOfDate = true
            return
        }
        let index = index
        let container = container
        let log = log
        running = Task { [weak self] in
            await Task.detached(priority: .utility) {
                do {
                    try index.refresh(from: container)
                } catch {
                    log.error("Couldn't work out the search index: \(String(reflecting: error), privacy: .public)")
                }
            }.value
            guard let self else { return }
            running = nil
            updated()
            if isOutOfDate {
                isOutOfDate = false
                refresh()
            }
        }
    }
}
