import AppKit
import Foundation
import Observation
import SwiftData
import TasksCore

/// Works something out from the journal's entries and days, and again whenever they change, while the
/// window it's for is in front. While another of the app's windows is, it waits, and catches up once
/// its own is in front again. A save in another of the store's contexts, such as an update being
/// added, counts as a change too, and so does one that deletes anything.
@MainActor
final class JournalWatch {
    private weak var model: AppModel?
    private var work: (AppModel) -> Void = { _ in }
    private var entries: ResultsObserver<JournalEntry, Never>?
    private var records: ResultsObserver<ItemDay, Never>?
    private weak var window: NSWindow?
    private var windowObservers: [NSObjectProtocol] = []
    /// Whether something it read has changed while its window was behind another.
    private var isOutOfDate = false
    private var saves: NSObjectProtocol?

    isolated deinit {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        if let saves { NotificationCenter.default.removeObserver(saves) }
    }

    /// Does `work` now, and again when any of the entries and days in `model`'s store that match
    /// change, or anything observable `work` reads does. It takes the place of any work before it.
    func start(model: AppModel, entries: Predicate<JournalEntry>, records: Predicate<ItemDay>, work: @escaping (AppModel) -> Void) {
        self.model = model
        self.work = work
        self.entries = try? ResultsObserver(filterBy: entries, sortBy: [], modelContext: model.context)
        self.records = try? ResultsObserver(filterBy: records, sortBy: [], modelContext: model.context)
        watchSaves()
        refresh()
    }

    /// Stops working anything out until it's started again.
    func stop() {
        (entries, records) = (nil, nil)
        work = { _ in }
    }

    /// Takes the window it's for, and catches up whenever it becomes key.
    func show(in window: NSWindow?) {
        guard window !== self.window else { return }
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        self.window = window
        windowObservers = window.map { InFront.whenInFront($0) { [weak self] in self?.catchUp() } } ?? []
    }

    /// Counts the saves the observers say nothing of: those in other contexts, and, as a workaround for
    /// `ResultsObserver` in macOS 27.2, which doesn't say when a record is deleted, deletions in this one.
    private func watchSaves() {
        guard saves == nil else { return }
        saves = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] note in
            nonisolated(unsafe) let saved = note.object as? ModelContext
            let deleted = note.userInfo?[ModelContext.NotificationKey.deletedIdentifiers.rawValue] as? [PersistentIdentifier]
            let deletes = deleted?.isEmpty == false
            MainActor.assumeIsolated {
                guard let self, let saved, let model = self.model, saved.container === model.container, deletes || saved !== model.context else {
                    return
                }
                Task { @MainActor in self.changed() }
            }
        }
    }

    private func refresh() {
        guard let model, let entries, let records else { return }
        isOutOfDate = false
        withObservationTracking {
            // The observers say when something changes. They can still hold a record just
            // deleted, and reading one stops the app, so the records come from the store.
            _ = entries.results.count
            _ = records.results.count
            _ = model.cloudSync.revision
            _ = model.today
            work(model)
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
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

/// The days of a run with something in their journals, kept up to date.
@MainActor
@Observable
final class JournalDays {
    private(set) var days: Set<LocalDate> = []

    @ObservationIgnored private var run: DayRun?
    @ObservationIgnored private let watch = JournalWatch()

    /// Gives the days of `run` in `model`'s store; none, and nothing's watched, when it's nil.
    func show(_ run: DayRun?, model: AppModel) {
        guard run != self.run else { return }
        self.run = run
        guard let run else {
            watch.stop()
            days = []
            return
        }
        let (first, last, none) = (run.first.storedDate, run.last.storedDate, Date.distantPast)
        watch.start(
            model: model, entries: #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last },
            records: #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last }
        ) { [weak self] model in
            let found = (try? Journal.filled(in: run, in: model.context)) ?? []
            if let self, found != days { days = found }
        }
    }

    /// Takes the window they're shown in.
    func show(in window: NSWindow?) { watch.show(in: window) }
}
