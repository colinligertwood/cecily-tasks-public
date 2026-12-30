import Foundation

/// How long ago items were done for Clear Done Items… to move them to the Trash.
public enum DoneAge: String, CaseIterable, Identifiable, Sendable {
    case month, sixMonths, year, anyTime

    public var id: Self { self }

    /// The choice in words: "More Than a Month Ago".
    public var name: String {
        switch self {
        case .month: "More Than a Month Ago"
        case .sixMonths: "More Than Six Months Ago"
        case .year: "More Than a Year Ago"
        case .anyTime: "At Any Time"
        }
    }

    /// When an item has to have been done before, counting back from `now` in `calendar`; nil
    /// for any time.
    public func cutoff(from now: Date, in calendar: Calendar) -> Date? {
        switch self {
        case .month: calendar.date(byAdding: .month, value: -1, to: now)
        case .sixMonths: calendar.date(byAdding: .month, value: -6, to: now)
        case .year: calendar.date(byAdding: .year, value: -1, to: now)
        case .anyTime: nil
        }
    }
}

/// What Clear Done Items… moves to the Trash.
public enum DoneCleanup {
    /// The done items of `items` under no task, done before `cutoff` (at any time, with nil), out
    /// of the Trash, not notes, and with no open subtask at any level. Each takes its subtasks to
    /// the Trash with it; a done subtask under a task that's still open, or under a note, stays.
    public static func items(_ items: [Item], doneBefore cutoff: Date?) -> [Item] {
        items.filter { item in
            guard item.parent == nil, item.isDone, !item.isTrashed else { return false }
            guard !item.descendants.contains(where: { $0.status == .open && $0.takesDone && !$0.isTrashed }) else { return false }
            guard let cutoff else { return true }
            return (item.completedAt ?? .distantPast) < cutoff
        }
    }

    /// How many items moving `taken` to the Trash moves, with their subtasks.
    public static func count(_ taken: [Item]) -> Int {
        taken.reduce(0) { total, item in total + 1 + item.descendants.count { !$0.isTrashed } }
    }
}
