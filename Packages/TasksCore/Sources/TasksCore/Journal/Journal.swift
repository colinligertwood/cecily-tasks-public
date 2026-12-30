import Foundation
import SwiftData

/// A line in a journal as it's read: something written, or what changed in an item, with the
/// logged entries made close together on one device read as one.
public struct JournalLine: Hashable, Sendable, Identifiable {
    public enum Content: Hashable, Sendable {
        /// An entry typed in, with its ID.
        case written(entry: UUID, text: String)
        /// What changed, each detail with what it was set to and, when an earlier entry knows,
        /// what it was before; and on the day's last change to its notes, how they changed that
        /// day.
        case logged(changes: [ItemDay.Change], values: [ItemDay.Change: JournalChange], notes: NotesChange?)
    }

    public let id: UUID
    /// The item it's about; nil for an entry about the day itself.
    public let itemID: UUID?
    /// The item's title then.
    public let title: String
    public let at: Date
    public let day: LocalDate
    public let device: String
    public var content: Content
}

/// One day of a journal of several (`Journal.days(_:in:)`, `Journal.matching`): its lines, or those
/// with the words of a filter, with the day's records of its items.
public struct JournalDayLines {
    public let day: LocalDate
    public let lines: [JournalLine]
    public let history: [ItemDay]
}

/// What a detail was set to, and what it was before when that's known.
public struct JournalChange: Hashable, Sendable {
    public var now: JournalValue
    public var was: JournalValue?

    public init(now: JournalValue, was: JournalValue? = nil) {
        self.now = now
        self.was = was
    }
}

/// How an item's notes changed on a day: the lines added and taken out, in the order they come
/// in the notes, or the notes as a whole when there's nothing earlier to compare them with.
public struct NotesChange: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case added, removed }

    public struct Line: Hashable, Sendable {
        public let kind: Kind
        public let text: String
    }

    public let lines: [Line]
    /// The notes, when there's nothing earlier to compare them with.
    public let whole: String?

    /// The lines added to `old` and taken out of it to make `new`, leaving out blank lines; the
    /// whole of `new` when there's no `old`.
    public static func between(_ old: String?, _ new: String) -> NotesChange {
        guard let old else { return NotesChange(lines: [], whole: new) }
        let before = old.components(separatedBy: .newlines)
        let after = new.components(separatedBy: .newlines)
        let difference = after.difference(from: before)
        var removed: Set<Int> = []
        var added: Set<Int> = []
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        var lines: [Line] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < before.count || newIndex < after.count {
            if oldIndex < before.count && removed.contains(oldIndex) {
                lines.append(Line(kind: .removed, text: before[oldIndex]))
                oldIndex += 1
            } else if newIndex < after.count && added.contains(newIndex) {
                lines.append(Line(kind: .added, text: after[newIndex]))
                newIndex += 1
            } else {
                oldIndex += 1
                newIndex += 1
            }
        }
        return NotesChange(lines: lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }, whole: nil)
    }
}

/// The journal: entries written about an item or a day, and the changes logged to each item,
/// read for a day or for an item.
public enum Journal {
    /// How close together an item's logged entries on one device are to be read as one.
    public static let foldWithin: TimeInterval = 5 * 60

    /// The changes to a subtask that a task's journal shows.
    static let subtaskChanges: [ItemDay.Change] = [.made, .task, .done, .reopened, .dropped, .trashed, .putBack, .deleted]

    /// Writes `text` as an entry about `item`, or about the day when there's none, at `now`, on
    /// the day `boundary` puts it in.
    @MainActor
    @discardableResult
    public static func write(
        _ text: String, about item: Item?, in context: ModelContext, at now: Date = .now, boundary: DayBoundary, calendar: Calendar
    )
        -> JournalEntry
    {
        let entry = JournalEntry()
        entry.kind = .written
        entry.text = text
        entry.itemID = item?.id
        entry.itemTitle = item?.title ?? ""
        entry.taskID = item?.parent?.id
        entry.at = now
        entry.localDay = boundary.day(at: now, in: calendar)
        entry.device = (try? context.fetch(FetchDescriptor<HistoryState>()).first?.device) ?? ""
        entry.createdAt = now
        entry.modifiedAt = now
        context.insert(entry)
        return entry
    }

    /// The undo of adding the entry with `id`: deleting it, and as its redo, making it again.
    public static func undoAdding(_ id: UUID, title: String = "") -> Clarifier.Undo {
        Clarifier.Undo(before: [], made: [RecordID(type: JournalEntry.recordType, name: id.uuidString)], title: title)
    }

    /// Deletes a written entry, without saving, and gives the undo that makes it again.
    @MainActor
    public static func delete(_ entry: JournalEntry, in context: ModelContext) -> Clarifier.Undo {
        let undo = Clarifier.Undo(before: [], removed: [(entry.recordID, entry.syncFields())], title: entry.itemTitle)
        context.delete(entry)
        return undo
    }

    /// The lines of every day's journal with every word of `query`, in what was written or the
    /// title of the item a line is about (`ItemSearch.has(_:words:)`), by day, newest first;
    /// none for a query with no words. The store finds the entries and days holding its longest
    /// word, and only the items among them are read further; with `indexed`, what a
    /// `SearchIndex` found for the query, it reads only those.
    @MainActor
    public static func matching(_ query: String, in context: ModelContext, indexed: SearchIndex.JournalFound? = nil) throws -> [JournalDayLines] {
        guard let probe = ItemSearch.searchWords(query).max(by: { $0.count < $1.count }) else { return [] }
        let entries: [JournalEntry]
        let records: [ItemDay]
        if let indexed {
            let entryIDs = Array(indexed.entries)
            let recordIDs = Array(indexed.records)
            entries = try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { entryIDs.contains($0.id) }))
            records = try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { recordIDs.contains($0.id) }))
        } else {
            entries = try context.fetch(
                FetchDescriptor<JournalEntry>(
                    predicate: #Predicate { $0.text.localizedStandardContains(probe) || $0.itemTitle.localizedStandardContains(probe) }))
            records = try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { $0.title.localizedStandardContains(probe) }))
        }
        var lines: [JournalLine] = []
        var itemDays: [UUID: Set<LocalDate>] = [:]
        for entry in entries where ItemSearch.has(entry.itemTitle + "\n" + entry.text, words: query) {
            guard let day = entry.localDay else { continue }
            if let id = entry.itemID {
                itemDays[id, default: []].insert(day)
            } else if entry.kind == .written {
                lines.append(writtenLine(entry))
            }
        }
        for record in records where !record.isCopy && ItemSearch.has(record.title, words: query) {
            if let id = record.itemID, let day = record.localDay { itemDays[id, default: []].insert(day) }
        }
        let wanted: [UUID?] = Array(itemDays.keys)
        let itemEntries = try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { wanted.contains($0.itemID) }))
        let history = try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { wanted.contains($0.itemID) }))
        let entriesByItem = Dictionary(grouping: itemEntries) { $0.itemID }
        let historyByItem = Dictionary(grouping: history) { $0.itemID }
        for (id, days) in itemDays {
            lines += self.lines(entries: entriesByItem[id] ?? [], history: historyByItem[id] ?? [], on: days).filter { matches($0, query) }
        }
        let byDay = Dictionary(grouping: lines) { $0.day }
        let historyByDay = Dictionary(grouping: history) { $0.localDay }
        return byDay.keys.sorted(by: >).map { day in
            JournalDayLines(day: day, lines: (byDay[day] ?? []).sorted(by: inOrder), history: historyByDay[day] ?? [])
        }
    }

    /// Whether `line` has every word of `query`, in its item's title or what was written.
    private static func matches(_ line: JournalLine, _ query: String) -> Bool {
        switch line.content {
        case .written(_, let text): ItemSearch.has(line.title + "\n" + text, words: query)
        case .logged: ItemSearch.has(line.title, words: query)
        }
    }

    /// The journal of each day of `run` with something in it, in order. A day's lines are in time
    /// order: what was written that day, about the day and about items, and every item's changes.
    @MainActor
    public static func days(_ run: DayRun, in context: ModelContext) throws -> [JournalDayLines] {
        let (entries, records) = try recorded(in: run, context)
        let ids = Set(entries.compactMap(\.itemID) + records.filter { !$0.isCopy }.compactMap(\.itemID))
        let wanted: [UUID?] = Array(ids)
        let itemEntries = try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { wanted.contains($0.itemID) }))
        let history = try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { wanted.contains($0.itemID) }))
        let entriesByItem = Dictionary(grouping: itemEntries) { $0.itemID }
        let historyByItem = Dictionary(grouping: history) { $0.itemID }
        let days = Set(entries.compactMap(\.localDay) + records.compactMap(\.localDay))
        var lines = entries.filter { $0.itemID == nil }.map(writtenLine)
        for id in ids {
            lines += self.lines(entries: entriesByItem[id] ?? [], history: historyByItem[id] ?? [], on: days)
        }
        let byDay = Dictionary(grouping: lines) { $0.day }
        let historyByDay = Dictionary(grouping: records) { $0.localDay }
        return byDay.keys.sorted().map { day in
            JournalDayLines(day: day, lines: (byDay[day] ?? []).sorted(by: inOrder), history: historyByDay[day] ?? [])
        }
    }

    /// The entries and the items' days on the days of `run`.
    @MainActor
    private static func recorded(in run: DayRun, _ context: ModelContext) throws -> (entries: [JournalEntry], records: [ItemDay]) {
        let (first, last, none) = (run.first.storedDate, run.last.storedDate, Date.distantPast)
        return (
            try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last })),
            try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { ($0.day ?? none) >= first && ($0.day ?? none) <= last }))
        )
    }

    /// The latest day before `day` with something in its journal, if there's one.
    @MainActor
    public static func day(before day: LocalDate, in context: ModelContext) -> LocalDate? {
        nearestDay(to: day, earlier: true, in: context)
    }

    /// The first day after `day` with something in its journal, if there's one.
    @MainActor
    public static func day(after day: LocalDate, in context: ModelContext) -> LocalDate? {
        nearestDay(to: day, earlier: false, in: context)
    }

    /// The nearest day before or after `day` with something in its journal, passing days that
    /// hold only copies of items' notes, which a day's journal leaves out.
    @MainActor
    private static func nearestDay(to day: LocalDate, earlier: Bool, in context: ModelContext) -> LocalDate? {
        var from = day
        while let next = nearestRecorded(to: from, earlier: earlier, in: context) {
            if hasLines(next, in: context) { return next }
            from = next
        }
        return nil
    }

    /// The nearest day before or after `day` with an entry or a day's record.
    @MainActor
    private static func nearestRecorded(to day: LocalDate, earlier: Bool, in context: ModelContext) -> LocalDate? {
        let stored = day.storedDate
        var entries: FetchDescriptor<JournalEntry>
        var records: FetchDescriptor<ItemDay>
        if earlier {
            let none = Date.distantFuture
            entries = FetchDescriptor(predicate: #Predicate { ($0.day ?? none) < stored }, sortBy: [SortDescriptor(\.day, order: .reverse)])
            records = FetchDescriptor(predicate: #Predicate { ($0.day ?? none) < stored }, sortBy: [SortDescriptor(\.day, order: .reverse)])
        } else {
            let none = Date.distantPast
            entries = FetchDescriptor(predicate: #Predicate { ($0.day ?? none) > stored }, sortBy: [SortDescriptor(\.day)])
            records = FetchDescriptor(predicate: #Predicate { ($0.day ?? none) > stored }, sortBy: [SortDescriptor(\.day)])
        }
        entries.fetchLimit = 1
        records.fetchLimit = 1
        let days = [(try? context.fetch(entries))?.first?.localDay, (try? context.fetch(records))?.first?.localDay].compactMap { $0 }
        return earlier ? days.max() : days.min()
    }

    /// Whether `day`'s journal has anything in it: an entry, or a day's record that isn't only a
    /// copy of an item's notes.
    @MainActor
    private static func hasLines(_ day: LocalDate, in context: ModelContext) -> Bool {
        let stored: Date? = day.storedDate
        var entries = FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.day == stored })
        entries.fetchLimit = 1
        if let found = try? context.fetch(entries), !found.isEmpty { return true }
        let records = (try? context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { $0.day == stored }))) ?? []
        return records.contains { !$0.isCopy }
    }

    /// The days of `run` with something in their journals, passing those that hold only copies of
    /// items' notes.
    @MainActor
    public static func filled(in run: DayRun, in context: ModelContext) throws -> Set<LocalDate> {
        let (entries, records) = try recorded(in: run, context)
        return Set(entries.compactMap(\.localDay) + records.filter { !$0.isCopy }.compactMap(\.localDay))
    }

    /// The journal of the item with `id`, in time order: what was written about it, its changes,
    /// and its subtasks being added, done and taken out.
    @MainActor
    public static func item(_ id: UUID, in context: ModelContext) throws -> [JournalLine] {
        let item: UUID? = id
        let entries = try context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.itemID == item || $0.taskID == item }))
        let history = try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { $0.itemID == item }))
        return self.item(id, entries: entries, history: history)
    }

    /// The journal of the item with `id`, from `entries`, its own and those whose task it is, and
    /// its `history`.
    public static func item(_ id: UUID, entries: [JournalEntry], history: [ItemDay]) -> [JournalLine] {
        let own = entries.filter { $0.itemID == id }
        let subtasks = entries.filter { $0.taskID == id && $0.itemID != id && $0.kind == .logged }
        var lines = self.lines(entries: own, history: history.filter { $0.itemID == id }, on: nil)
        for (_, subtask) in Dictionary(grouping: subtasks, by: \.itemID) {
            lines += self.lines(entries: subtask, history: [], on: nil).compactMap(subtaskLine)
        }
        return lines.sorted(by: inOrder)
    }

    /// One item's lines on `days`, or on every day when nil, from all its `entries` and `history`
    /// (earlier days' are what changes are compared with).
    static func lines(entries: [JournalEntry], history: [ItemDay], on days: Set<LocalDate>?) -> [JournalLine] {
        func wanted(_ day: LocalDate?) -> Bool { day.map { days?.contains($0) ?? true } ?? false }
        let ordered = entries.sorted { ($0.at ?? .distantPast, $0.id.uuidString) < ($1.at ?? .distantPast, $1.id.uuidString) }

        var known: [ItemDay.Change: JournalValue] = [:]
        var logged: [JournalLine] = []
        for entry in ordered where entry.kind == .logged {
            var values: [ItemDay.Change: JournalChange] = [:]
            for (change, value) in entry.values {
                values[change] = JournalChange(now: value, was: known[change])
                if change != .raised { known[change] = value }
            }
            guard wanted(entry.localDay), let day = entry.localDay, let at = entry.at else { continue }
            logged.append(
                JournalLine(
                    id: entry.id, itemID: entry.itemID, title: entry.itemTitle, at: at, day: day, device: entry.device,
                    content: .logged(changes: entry.changes, values: values, notes: nil)))
        }
        var lines = fold(logged)

        let days = Set(history.filter { !$0.isCopy && wanted($0.localDay) }.compactMap(\.localDay))
        for day in days {
            let records = history.filter { $0.localDay == day && !$0.isCopy }
            for record in records where !lines.contains(where: { $0.day == day && $0.device == record.device }) {
                guard let at = record.firstChangeAt else { continue }
                lines.append(
                    JournalLine(
                        id: record.id, itemID: record.itemID, title: record.title, at: at, day: day, device: record.device,
                        content: .logged(changes: record.changes.filter { $0 != .order }, values: [:], notes: nil)))
            }
            guard let notes = notesChange(on: day, history: history) else { continue }
            let changedNotes = lines.indices.filter { lines[$0].day == day && lines[$0].changes.contains(.notes) }
            guard let last = changedNotes.max(by: { lines[$0].at < lines[$1].at }),
                case .logged(let changes, let values, _) = lines[last].content
            else { continue }
            lines[last].content = .logged(changes: changes, values: values, notes: notes)
        }

        let written = ordered.filter { $0.kind == .written && wanted($0.localDay) }.map(writtenLine)
        return (lines + written).sorted(by: inOrder)
    }

    /// How the notes changed on `day`: its last copy of them, from any device, against the last
    /// one before the day's first change, or a copy made that day before it.
    static func notesChange(on day: LocalDate, history: [ItemDay]) -> NotesChange? {
        let records = history.filter { $0.localDay == day && !$0.isCopy }
        guard
            let end = records.filter({ $0.notes != nil }).max(by: { ($0.lastChangeAt ?? .distantPast) < ($1.lastChangeAt ?? .distantPast) }),
            let notes = end.notes
        else { return nil }
        let start = records.compactMap(\.firstChangeAt).min() ?? .distantPast
        let before = history.filter { record in
            guard record.notes != nil, let recordDay = record.localDay else { return false }
            return recordDay < day || (record.isCopy && recordDay == day && (record.lastChangeAt ?? .distantFuture) <= start)
        }
        let baseline = before.max { ($0.lastChangeAt ?? .distantPast) < ($1.lastChangeAt ?? .distantPast) }
        return NotesChange.between(baseline?.notes, notes)
    }

    /// The logged lines, each item's on one device and day made within `foldWithin` of the one
    /// before read as one: what changed in any of them, each detail as the last set it, and as
    /// it was before the first.
    static func fold(_ lines: [JournalLine]) -> [JournalLine] {
        var folded: [JournalLine] = []
        var last: [String: Int] = [:]
        var latest: [Int: Date] = [:]
        for line in lines.sorted(by: inOrder) {
            guard case .logged(let changes, let values, _) = line.content else { continue }
            let key = "\(line.itemID?.uuidString ?? "") \(line.day) \(line.device)"
            if let index = last[key], let previousAt = latest[index], line.at.timeIntervalSince(previousAt) <= foldWithin,
                case .logged(let earlierChanges, let earlierValues, let notes) = folded[index].content
            {
                var merged = earlierValues
                for (change, value) in values {
                    merged[change] = JournalChange(now: value.now, was: earlierValues[change].map(\.was) ?? value.was)
                }
                if let raised = values[.raised], let earlier = earlierValues[.raised], raised.now.flag == earlier.now.flag {
                    merged[.raised] = JournalChange(
                        now: JournalValue(texts: (earlier.now.texts ?? []) + (raised.now.texts ?? []), flag: raised.now.flag))
                }
                folded[index].content = .logged(
                    changes: earlierChanges + changes.filter { !earlierChanges.contains($0) }, values: merged, notes: notes)
                latest[index] = line.at
            } else {
                last[key] = folded.count
                latest[folded.count] = line.at
                folded.append(line)
            }
        }
        return folded
    }

    private static func writtenLine(_ entry: JournalEntry) -> JournalLine {
        JournalLine(
            id: entry.id, itemID: entry.itemID, title: entry.itemTitle, at: entry.at ?? entry.createdAt,
            day: entry.localDay ?? LocalDate(day: entry.createdAt), device: entry.device, content: .written(entry: entry.id, text: entry.text))
    }

    /// A subtask's line as its task's journal shows it: only its being added, done and taken out.
    private static func subtaskLine(_ line: JournalLine) -> JournalLine? {
        guard case .logged(let changes, let values, _) = line.content else { return nil }
        let shown = changes.filter(subtaskChanges.contains)
        guard !shown.isEmpty else { return nil }
        var copy = line
        copy.content = .logged(changes: shown, values: values.filter { shown.contains($0.key) }, notes: nil)
        return copy
    }

    private static func inOrder(_ a: JournalLine, _ b: JournalLine) -> Bool {
        (a.at, a.id.uuidString) < (b.at, b.id.uuidString)
    }
}

extension JournalLine {
    /// What changed, for a logged line; nothing for a written one.
    public var changes: [ItemDay.Change] {
        if case .logged(let changes, _, _) = content { changes } else { [] }
    }
}
