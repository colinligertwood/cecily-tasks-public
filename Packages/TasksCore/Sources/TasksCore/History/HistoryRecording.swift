import Foundation
import OSLog
import SwiftData

/// Keeps a store's history recorded while the app runs: what's been saved since the last time
/// when it starts, then each save a moment after it's made, and whenever the app asks, as when
/// it comes to the front or goes.
@MainActor
public final class HistoryRecording {
    private let container: ModelContainer
    private let calendar: Calendar
    private let delay: Duration
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "history")

    /// Starts recording `container`'s saves, each `delay` after it's made, so saves close together
    /// are recorded at once.
    public init(container: ModelContainer, calendar: Calendar = .current, delay: Duration = .seconds(1)) {
        self.container = container
        self.calendar = calendar
        self.delay = delay
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] note in
            nonisolated(unsafe) let saved = note.object as? ModelContext
            MainActor.assumeIsolated {
                if let saved { self?.contextDidSave(saved) }
            }
        }
        recordNow()
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        pending?.cancel()
    }

    /// Records what's been saved since the last time, now.
    public func recordNow() {
        pending?.cancel()
        pending = nil
        do {
            try HistoryRecorder.record(in: container, calendar: calendar)
        } catch {
            log.error("Couldn't record the history: \(String(reflecting: error), privacy: .public) \((error as NSError).userInfo, privacy: .public)")
        }
    }

    private func contextDidSave(_ context: ModelContext) {
        guard context.container === container, context.author != HistoryRecorder.author else { return }
        pending?.cancel()
        pending = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.recordNow()
        }
    }
}
