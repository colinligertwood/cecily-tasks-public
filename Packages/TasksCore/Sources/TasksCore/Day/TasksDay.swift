import Foundation
import Observation
import SwiftData

/// The day it is, by the day boundary in the settings, and when it started, moving on by itself as
/// the next day starts. `newDay` is told each time the day changes.
@MainActor
@Observable
public final class TasksDay {
    public private(set) var today: LocalDate
    /// When `today` started. Items done since then stay in their lists, struck through.
    public private(set) var start: Date
    public private(set) var boundary: DayBoundary
    @ObservationIgnored public var newDay: () -> Void = {}
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var next: Task<Void, Never>?

    /// The day now, by the settings in `context`.
    public init(context: ModelContext) {
        self.context = context
        let boundary = DayBoundary()
        self.boundary = boundary
        let today = boundary.day(at: .now, in: .current)
        self.today = today
        start = boundary.start(of: today, in: .current)
        refresh()
    }

    /// Reads the day boundary again and works out the day, then waits for the next to start.
    public func refresh() {
        let settings = try? context.fetch(FetchDescriptor<AppSettings>()).first
        let boundary = DayBoundary(minutes: settings?.dayBoundaryTime ?? DayBoundary().minutes)
        if boundary != self.boundary { self.boundary = boundary }
        let now = Date.now
        let day = boundary.day(at: now, in: .current)
        let start = boundary.start(of: day, in: .current)
        if start != self.start { self.start = start }
        if day != today {
            today = day
            newDay()
        }
        let wait = boundary.nextStart(after: now, in: .current).timeIntervalSince(now)
        next?.cancel()
        next = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
