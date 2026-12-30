import Foundation

/// What one item went through on one day, as a journal sets it: what was written about it, the
/// lines added to its notes, the changes that matter said in full, and the rest only named.
public struct JournalGroup: Hashable, Sendable, Identifiable {
    public struct Written: Hashable, Sendable, Identifiable {
        public let id: UUID
        public let at: Date
        public let text: String
    }

    /// A change that matters, with what it set and was.
    public struct Change: Hashable, Sendable {
        public let change: ItemDay.Change
        public let value: JournalChange?
    }

    /// A subtask added, done or taken out, in its task's journal.
    public struct Subtask: Hashable, Sendable {
        public let title: String
        public let change: ItemDay.Change
    }

    public var id: String { "\(itemID.uuidString) \(day)" }
    public let itemID: UUID
    public let day: LocalDate
    /// Its title, as it was at its last change that day.
    public let title: String
    /// Its area and list then: "Home · Actions"; nil when its day's record doesn't say.
    public let place: String?
    /// When it was last changed or written about that day.
    public let last: Date
    /// What was written about it that day, in time order.
    public let written: [Written]
    /// The lines added to its notes that day, or its notes when there's nothing earlier to
    /// compare them with.
    public let added: [String]
    /// How many lines were taken out of its notes that day.
    public let removed: Int
    /// The changes that matter, in `ItemDay.Change`'s order.
    public let changes: [Change]
    /// The other changes, only named.
    public let mundane: [ItemDay.Change]
    /// Its subtasks added, done and taken out, in its own journal.
    public let subtasks: [Subtask]
    /// Whether it was deleted for good that day, so there's nothing to open.
    public let isGone: Bool

    /// Whether nothing about it matters more than its being changed.
    public var isQuiet: Bool { written.isEmpty && added.isEmpty && changes.isEmpty && subtasks.isEmpty }
}

/// A day's or an item's journal as it's set: each item's lines on a day as one group, at the time
/// it was last changed, and the entries written about the day itself apart.
public enum JournalDigest {
    /// The changes said in full. The rest are only named.
    public static let telling: Set<ItemDay.Change> = [
        .made, .done, .reopened, .dropped, .list, .waitingFor, .due, .scheduled, .raised, .trashed, .putBack, .deleted,
    ]

    /// `lines`, from `Journal.day` or `Journal.item`: the entries about the day itself, in time
    /// order, and a group for each item on each day, in time order of their last change. The
    /// lines about another item than `owner` that a task's journal has, its subtasks', go in the
    /// task's groups. `history` gives each item's place on each day.
    public static func groups(_ lines: [JournalLine], history: [ItemDay], owner: UUID? = nil) -> (days: [JournalLine], groups: [JournalGroup]) {
        let days = lines.filter { $0.itemID == nil }.sorted { $0.at < $1.at }
        var byGroup: [String: [JournalLine]] = [:]
        var order: [String] = []
        for line in lines {
            guard let id = owner ?? line.itemID else { continue }
            let key = "\(id.uuidString) \(line.day)"
            if byGroup[key] == nil { order.append(key) }
            byGroup[key, default: []].append(line)
        }
        let groups = order.compactMap { key -> JournalGroup? in
            guard let lines = byGroup[key], let first = lines.first, let id = owner ?? first.itemID else { return nil }
            return group(of: id, on: first.day, lines.sorted { $0.at < $1.at }, history: history)
        }
        return (days, groups.sorted { ($0.last, $0.id) < ($1.last, $1.id) })
    }

    /// `groups`, in time order, as a day's lines: groups next to each other that had the same
    /// changes that matter, set to the same, and nothing else that matters, last changed in the
    /// same save, as one; and those with only small changes in the same save as one.
    public static func lines(_ groups: [JournalGroup]) -> [Line] {
        var rows: [[JournalGroup]] = []
        var lastKey: String?
        for group in groups {
            let key = shared(group)
            if let key, key == lastKey, !rows.isEmpty {
                rows[rows.count - 1].append(group)
            } else {
                rows.append([group])
            }
            lastKey = key
        }
        return rows.map { $0.count == 1 ? .one($0[0]) : .several($0) }
    }

    /// What a group shares with others that can be set as one with it: the save it was last
    /// changed in and its changes that matter, as they were set; nil for one with something
    /// written or added to its notes.
    private static func shared(_ group: JournalGroup) -> String? {
        guard group.written.isEmpty, group.added.isEmpty, group.subtasks.isEmpty else { return nil }
        let changes = group.changes.map { "\($0.change.rawValue)=\(String(describing: $0.value?.now))" }
        return "\(group.last.timeIntervalSinceReferenceDate) \(changes.joined(separator: " "))"
    }

    /// `changes` without what came of another of them: the dates taken off an item moved to
    /// Someday, and an item's being put in Actions, or no longer waiting, when it was scheduled.
    static func withoutSideEffects(_ changes: [ItemDay.Change], _ values: [ItemDay.Change: JournalChange]) -> [ItemDay.Change] {
        func cleared(_ change: ItemDay.Change) -> Bool { values[change]?.now.isCleared == true }
        let toSomeday = changes.contains(.list) && values[.list]?.now.text == Bucket.someday.rawValue
        let scheduled = changes.contains(.scheduled) && values[.scheduled].map { !$0.now.isCleared } == true
        return changes.filter { change in
            switch change {
            case .scheduled, .due, .hideUntil, .followUp: !(toSomeday && cleared(change))
            case .list: !(scheduled && values[.list]?.now.text == Bucket.action.rawValue)
            case .waitingFor: !(scheduled && cleared(.waitingFor))
            default: true
            }
        }
    }

    /// The changes to whether an item is done, of which only the last made in a day is said.
    static let status: Set<ItemDay.Change> = [.done, .reopened, .dropped]
    /// The changes to whether an item is in the Trash.
    static let trash: Set<ItemDay.Change> = [.trashed, .putBack, .deleted]

    /// What a day's `events`, in the order they were made, left of an item's being done and
    /// being in the Trash: the last change to whether it's done; and moved to the Trash or put
    /// back, as the last of them left it, nothing when it was put back from the Trash it was moved
    /// to that day. Deleted, it's only deleted.
    static func outcome(of events: [ItemDay.Change]) -> [ItemDay.Change] {
        let status = events.last(where: Self.status.contains)
        var inTrash: ItemDay.Change?
        for event in events where trash.contains(event) {
            switch event {
            case .trashed: inTrash = .trashed
            case .putBack: inTrash = inTrash == .trashed ? nil : .putBack
            default: inTrash = .deleted
            }
            if inTrash == .deleted { break }
        }
        if inTrash == .deleted { return [.deleted] }
        return [status, inTrash].compactMap(\.self)
    }

    private static let rank = Dictionary(uniqueKeysWithValues: ItemDay.Change.allCases.enumerated().map { ($1, $0) })

    private static func group(of id: UUID, on day: LocalDate, _ lines: [JournalLine], history: [ItemDay]) -> JournalGroup {
        var written: [JournalGroup.Written] = []
        var values: [ItemDay.Change: JournalChange] = [:]
        var seen: [ItemDay.Change] = []
        /// Every change, in the order they were made, each as often as it was made.
        var events: [ItemDay.Change] = []
        var added: [String] = []
        var removed = 0
        var subtasks: [JournalGroup.Subtask] = []
        var title = ""
        for line in lines {
            if line.itemID != id {
                for change in line.changes where Journal.subtaskChanges.contains(change) {
                    subtasks.append(JournalGroup.Subtask(title: line.title, change: change))
                }
                continue
            }
            title = line.title
            switch line.content {
            case .written(let entry, let text):
                written.append(JournalGroup.Written(id: entry, at: line.at, text: text))
            case .logged(let changes, let lineValues, let notes):
                for change in changes where !seen.contains(change) { seen.append(change) }
                events += changes
                for (change, value) in lineValues {
                    values[change] = JournalChange(now: value.now, was: values[change].map(\.was) ?? value.was)
                }
                if let notes {
                    if let whole = notes.whole {
                        added = whole.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    } else {
                        added = notes.lines.filter { $0.kind == .added }.map(\.text)
                        removed = notes.lines.count { $0.kind == .removed }
                    }
                }
            }
        }
        let made = seen.contains(.made)
        seen.removeAll { $0 == .order || ($0 == .list && made) || Self.status.contains($0) || Self.trash.contains($0) }
        seen += Self.outcome(of: events)
        seen = Self.withoutSideEffects(seen, values)
        let changes = seen.filter(telling.contains).sorted { rank[$0, default: 0] < rank[$1, default: 0] }
            .map { JournalGroup.Change(change: $0, value: values[$0]) }
        var mundane = seen.filter { !telling.contains($0) && $0 != .notes }
        if seen.contains(.notes) && added.isEmpty { mundane.append(.notes) }
        let record = history.filter { $0.itemID == id && $0.localDay == day && !$0.isCopy }
            .max { ($0.lastChangeAt ?? .distantPast) < ($1.lastChangeAt ?? .distantPast) }
        let place = record.flatMap { record -> String? in
            let parts = [record.areaName, record.list?.title].compactMap { $0 }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        return JournalGroup(
            itemID: id, day: day, title: title.isEmpty ? (record?.title ?? "") : title, place: place, last: lines.map(\.at).max() ?? .distantPast,
            written: written, added: added, removed: removed, changes: changes, mundane: mundane, subtasks: subtasks,
            isGone: seen.contains(.deleted))
    }
}

extension JournalDigest {
    /// A line of a day's journal: one item's group, or the groups of several items that had the
    /// same changes that matter, and nothing else that matters, in the same save, or only small
    /// changes in the same save.
    public enum Line: Hashable, Sendable {
        case one(JournalGroup)
        case several([JournalGroup])
    }
}
