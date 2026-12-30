import Foundation
import SwiftData

/// Finding items by the words in their titles, notes and attachments' file names.
/// Each word typed has to start a word somewhere in the item, in any order, ignoring case
/// and accents: "dent appo" finds "Dentist appointment".
public enum ItemSearch {
    /// Narrows what's found, beyond the words.
    public struct Filter: Equatable, Sendable {
        public enum Status: String, CaseIterable, Sendable {
            case any
            case open
            case done
        }

        /// Only items with this context.
        public var context: UUID?
        public var status: Status
        /// Only items with an attachment.
        public var hasAttachments: Bool

        public init(context: UUID? = nil, status: Status = .any, hasAttachments: Bool = false) {
            self.context = context
            self.status = status
            self.hasAttachments = hasAttachments
        }

        /// Whether it narrows anything.
        public var isOn: Bool { self != Filter() }
    }

    /// An item found, with the part of its notes that has the first word found, when its notes
    /// have one of the words and its title doesn't have them all.
    public struct Result: Identifiable {
        public let item: Item
        public let excerpt: String?
        public var id: UUID { item.id }
    }

    /// The items found in one list.
    public struct Group: Identifiable {
        public let bucket: Bucket
        public let results: [Result]
        public var id: Bucket { bucket }
    }

    /// The lists results are grouped in, in this order.
    public static let buckets: [Bucket] = [.inbox, .action, .waiting, .someday, .reference]

    /// `items` that have every word of `query`, in their titles, notes, attachments' names, people
    /// or what's written in their `journals` (each item's written entries, by its ID), and pass
    /// `filter` and `keeping`, grouped by list, open ones first and then the most recently
    /// changed. Items in the Trash or dropped are left out, and nothing is found for a query with
    /// no words. With `indexed`, what a `SearchIndex` found for the query in everything, each
    /// found item's ID with the words around where it's found (`SearchIndex.excerpts`), the items
    /// are those, with those words as their excerpts unless their title has every word.
    public static func results(
        _ items: [Item], query: String, filter: Filter = Filter(), journals: [UUID: [String]] = [:], indexed: [UUID: String]? = nil,
        keeping: (Item) -> Bool = { _ in true }
    ) -> [Group] {
        let wanted = words(in: query)
        guard !wanted.isEmpty else { return [] }
        var found: [Bucket: [Result]] = [:]
        let candidates = indexed.map { ids in items.filter { ids[$0.id] != nil } } ?? items
        for item in candidates where !item.isTrashed && item.status != .dropped && passes(item, filter) && keeping(item) {
            let result: Result?
            if let excerpt = indexed?[item.id] {
                let title = words(in: item.title)
                let titleHasAll = wanted.allSatisfy { word in title.contains { $0.hasPrefix(word) } }
                result = Result(item: item, excerpt: titleHasAll || excerpt.isEmpty ? nil : excerpt)
            } else {
                result = match(item, wanted, journal: journals[item.id] ?? [])
            }
            guard let result else { continue }
            found[item.list, default: []].append(result)
        }
        return buckets.compactMap { bucket in
            guard let results = found[bucket] else { return nil }
            let sorted = results.sorted {
                let (a, b) = ($0.item, $1.item)
                if (a.status == .open) != (b.status == .open) { return a.status == .open }
                return (a.modifiedAt, a.createdAt) > (b.modifiedAt, b.createdAt)
            }
            return Group(bucket: bucket, results: sorted)
        }
    }

    /// The calendar `events` whose titles have every word of `query`, each repeating event once:
    /// the first of its occurrences that hasn't ended by `now`, or else its last. Soonest first,
    /// and none for a query with no words.
    public static func events(_ events: [CalendarEvent], query: String, now: Date) -> [CalendarEvent] {
        let wanted = words(in: query)
        guard !wanted.isEmpty else { return [] }
        let found = events.filter { event in
            let title = words(in: event.title)
            return wanted.allSatisfy { word in title.contains { $0.hasPrefix(word) } }
        }
        var bySeries: [String: CalendarEvent] = [:]
        var alone: [CalendarEvent] = []
        for event in found.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            guard !event.seriesID.isEmpty else {
                alone.append(event)
                continue
            }
            if let kept = bySeries[event.seriesID], kept.end > now { continue }
            bySeries[event.seriesID] = event
        }
        return (alone + bySeries.values).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Whether `item`, or a note or subtask under it, has every word of `query` in its title, notes
    /// or attachments' names, as search finds them; true for a query with no words. With
    /// `indexed`, the IDs a `SearchIndex` found for the query in their own words, it's whether
    /// one of them is among those.
    public static func matches(_ item: Item, words query: String, indexed: Set<UUID>? = nil) -> Bool {
        let wanted = words(in: query)
        guard !wanted.isEmpty else { return true }
        if let indexed { return ([item] + item.descendants).contains { indexed.contains($0.id) } }
        return ([item] + item.descendants).contains { has($0, wanted) }
    }

    /// Whether `item` itself has every word of `query` in its title, notes or attachments' names;
    /// true for a query with no words.
    public static func has(_ item: Item, words query: String) -> Bool {
        let wanted = words(in: query)
        return wanted.isEmpty || has(item, wanted)
    }

    /// Whether `text` has every word of `query`, each the start of one of its words, as search
    /// finds them; true for a query with no words. Markdown's marks aren't letters, so they part
    /// words as spaces do.
    public static func has(_ text: String, words query: String) -> Bool {
        let wanted = words(in: query)
        let all = words(in: text)
        return wanted.allSatisfy { word in all.contains { $0.hasPrefix(word) } }
    }

    /// The words of `query` as they're found, without their case or accents.
    public static func searchWords(_ query: String) -> [String] {
        words(in: query)
    }

    /// Whether `query` has no words to find.
    public static func isEmpty(_ query: String) -> Bool {
        words(in: query).isEmpty
    }

    private static func has(_ item: Item, _ wanted: [String]) -> Bool {
        let all = words(in: item.title) + words(in: MarkdownText.plain(item.body)) + (item.attachments ?? []).flatMap { words(in: $0.filename) }
        return wanted.allSatisfy { word in all.contains { $0.hasPrefix(word) } }
    }

    private static func passes(_ item: Item, _ filter: Filter) -> Bool {
        if let context = filter.context, !(item.contexts ?? []).contains(where: { $0.id == context }) { return false }
        switch filter.status {
        case .any: break
        case .open: if item.status == .dropped || item.isDone { return false }
        case .done: if !item.isDone { return false }
        }
        if filter.hasAttachments, (item.attachments ?? []).isEmpty { return false }
        return true
    }

    private static func match(_ item: Item, _ wanted: [String], journal: [String]) -> Result? {
        let title = words(in: item.title)
        let notes = MarkdownText.plain(item.body)
        let noteWords = words(in: notes)
        let files = (item.attachments ?? []).flatMap { words(in: $0.filename) }
        let people = (item.promisedTo + [item.waitingOn].compactMap(\.self)).flatMap { words(in: $0) }
        let written = journal.map(MarkdownText.plain)
        let all = title + noteWords + files + people + written.flatMap(words)
        guard wanted.allSatisfy({ word in all.contains { $0.hasPrefix(word) } }) else { return nil }
        let titleHasAll = wanted.allSatisfy { word in title.contains { $0.hasPrefix(word) } }
        guard !titleHasAll else { return Result(item: item, excerpt: nil) }
        let excerpt = self.excerpt(notes, around: wanted) ?? written.lazy.compactMap { self.excerpt($0, around: wanted) }.first
        return Result(item: item, excerpt: excerpt)
    }

    /// What's been written in each item's journal, by the item's ID, newest first.
    public static func journals(in context: ModelContext) -> [UUID: [String]] {
        let written = JournalEntry.Kind.written.rawValue
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.kindRaw == written && $0.itemID != nil }))) ?? []
        var journals: [UUID: [String]] = [:]
        for entry in entries.sorted(by: { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }) {
            if let id = entry.itemID { journals[id, default: []].append(entry.text) }
        }
        return journals
    }

    /// `notes` from a few words before the first word that starts with one of `wanted`, with "…"
    /// in front when it doesn't start at the beginning; nil when no word in it matches.
    static func excerpt(_ notes: String, around wanted: [String], wordsBefore: Int = 3) -> String? {
        var starts: [String.Index] = []
        var index = notes.startIndex
        var inWord = false
        while index < notes.endIndex {
            let isWord = notes[index].isLetter || notes[index].isNumber
            if isWord && !inWord { starts.append(index) }
            inWord = isWord
            index = notes.index(after: index)
        }
        guard
            let first = starts.firstIndex(where: { start in
                let word = fold(String(notes[start...].prefix { $0.isLetter || $0.isNumber }))
                return wanted.contains { word.hasPrefix($0) }
            })
        else { return nil }
        let from = max(first - wordsBefore, 0)
        let text = String(notes[starts[from]...])
        return from == 0 ? text : "…" + text
    }

    private static func words(in text: String) -> [String] {
        fold(text).split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// The searches made last, most recent first, kept on the device.
public enum RecentSearches {
    /// How many are kept.
    public static let limit = 10

    /// `recent` with `query` first, trimmed, once, ignoring case; unchanged for an empty query.
    public static func adding(_ query: String, to recent: [String]) -> [String] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return recent }
        let others = recent.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        return Array(([query] + others).prefix(limit))
    }
}
