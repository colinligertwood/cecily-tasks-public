import Foundation
import OSLog
import SQLite3
import SwiftData

/// A full-text index of a store's words, kept on the device beside the store and never synced:
/// each item's title, notes made plain and attachments' names (`Scope.own`), with who it's for or
/// waiting for and what's written in its journal besides (`Scope.everything`); each journal
/// entry's item title and text; and each day's record's title. It's worked out from the store, so
/// it can always be made again: `refresh(from:)` rewrites only what's changed since the last
/// time, by each record's stamp, and drops what's gone. A query is each word typed, as the start
/// of a word, without its case or accents, as search finds them. Safe to use from any thread.
public final class SearchIndex: @unchecked Sendable {
    /// Which of an item's words a query looks in.
    public enum Scope: Sendable {
        /// Its title, notes and attachments' names, as a list's filter reads them.
        case own
        /// Those, and who it's for or waiting for and its journal, as search reads them.
        case everything
    }

    /// What a query for the Journal finds: entries, and days' records, by their IDs.
    public struct JournalFound: Sendable {
        public let entries: Set<UUID>
        public let records: Set<UUID>
    }

    private var database: OpaquePointer?
    private let lock = NSLock()
    private var ready = false
    private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "search")

    /// The index in the file at `url`, made there when there's none, or one in memory when `url`
    /// is nil. One that can't be read is made again.
    public init(at url: URL?) throws {
        let path = url?.path(percentEncoded: false) ?? ":memory:"
        if try open(path) { return }
        if let url {
            sqlite3_close(database)
            database = nil
            try? FileManager.default.removeItem(at: url)
            if try open(path) { return }
        }
        throw Failure.cantOpen
    }

    deinit {
        sqlite3_close(database)
    }

    enum Failure: Error {
        case cantOpen
        case statement(String)
    }

    /// Whether it's been worked out from the store at least once, so its queries can be used.
    public var isReady: Bool {
        lock.withLock { ready }
    }

    // MARK: Querying

    /// The IDs of the items with every word of `query` in `scope`; nil while it isn't ready, or
    /// for a query with no words.
    public func items(withWords query: String, in scope: Scope) -> Set<UUID>? {
        let words = ItemSearch.searchWords(query)
        guard !words.isEmpty else { return nil }
        let match = words.map { scope == .own ? "own : \(Self.term($0))" : Self.term($0) }.joined(separator: " AND ")
        return lock.withLock {
            guard ready else { return nil }
            return Set(ids(of: "item", matching: match))
        }
    }

    /// The items with every word of `query` in everything, by ID, each with a few words around
    /// where they're found, as plain text, for search's excerpts; nil while it isn't ready, or for
    /// a query with no words.
    public func excerpts(withWords query: String) -> [UUID: String]? {
        let words = ItemSearch.searchWords(query)
        guard !words.isEmpty else { return nil }
        let match = words.map(Self.term).joined(separator: " AND ")
        return lock.withLock { () -> [UUID: String]? in
            guard ready else { return nil }
            var found: [UUID: String] = [:]
            self.query("SELECT id, snippet(words, -1, '', '', '…', 12) FROM words WHERE words MATCH ?1 AND kind = 'item'", [match]) { row in
                guard let text = sqlite3_column_text(row, 0), let id = UUID(uuidString: String(cString: text)) else { return }
                found[id] = sqlite3_column_text(row, 1).map { String(cString: $0).replacingOccurrences(of: "\n", with: " ") } ?? ""
            }
            return found
        }
    }

    /// The journal entries and days' records with every word of `query`, in what was written and
    /// the item's title; nil while it isn't ready, or for a query with no words.
    public func journal(withWords query: String) -> JournalFound? {
        let words = ItemSearch.searchWords(query)
        guard !words.isEmpty else { return nil }
        let match = words.map(Self.term).joined(separator: " AND ")
        return lock.withLock {
            guard ready else { return nil }
            return JournalFound(entries: Set(ids(of: "entry", matching: match)), records: Set(ids(of: "record", matching: match)))
        }
    }

    /// A word as the start of a word, quoted for FTS5.
    private static func term(_ word: String) -> String {
        "\"" + word.replacingOccurrences(of: "\"", with: "\"\"") + "\"*"
    }

    private func ids(of kind: String, matching match: String) -> [UUID] {
        var found: [UUID] = []
        query("SELECT id FROM words WHERE words MATCH ?1 AND kind = ?2", [match, kind]) { row in
            if let text = sqlite3_column_text(row, 0), let id = UUID(uuidString: String(cString: text)) { found.append(id) }
        }
        return found
    }

    // MARK: Keeping it current

    /// One row's words and stamp, as the store has them now.
    struct Row {
        let kind: String
        let id: UUID
        let stamp: String
        let own: String
        let more: String
    }

    /// Works the index out from the store in a context of its own: rows whose stamp has changed
    /// are written again, new ones added, and those no longer in the store dropped. Notes and
    /// journal texts are made plain only for the rows written. Run it away from the main thread.
    public func refresh(from container: ModelContainer) throws {
        let context = ModelContext(container)
        let stamps = lock.withLock { storedStamps() }
        var rows: [Row] = []
        var seen = Set<String>()

        let written = JournalEntry.Kind.written.rawValue
        let entries = try context.fetch(FetchDescriptor<JournalEntry>())
        var journals: [UUID: [JournalEntry]] = [:]
        for entry in entries {
            let stamp = "\(entry.modifiedAt.timeIntervalSinceReferenceDate)"
            let key = "entry \(entry.id)"
            seen.insert(key)
            if entry.kindRaw == written, let item = entry.itemID { journals[item, default: []].append(entry) }
            guard stamps[key] != stamp else { continue }
            rows.append(Row(kind: "entry", id: entry.id, stamp: stamp, own: entry.itemTitle + "\n" + MarkdownText.plain(entry.text), more: ""))
        }

        for item in try context.fetch(FetchDescriptor<Item>()) {
            let journal = (journals[item.id] ?? []).sorted { $0.id.uuidString < $1.id.uuidString }
            let stamp = ([item.modifiedAt] + journal.map(\.modifiedAt)).map { "\($0.timeIntervalSinceReferenceDate)" }.joined(separator: " ")
            let key = "item \(item.id)"
            seen.insert(key)
            guard stamps[key] != stamp else { continue }
            let own = ([item.title, MarkdownText.plain(item.body)] + (item.attachments ?? []).map(\.filename)).joined(separator: "\n")
            let more = (item.promisedTo + [item.waitingOn].compactMap(\.self) + journal.map { MarkdownText.plain($0.text) }).joined(separator: "\n")
            rows.append(Row(kind: "item", id: item.id, stamp: stamp, own: own, more: more))
        }

        for record in try context.fetch(FetchDescriptor<ItemDay>()) where !record.isCopy {
            let stamp = "\(record.modifiedAt.timeIntervalSinceReferenceDate) \(record.title)"
            let key = "record \(record.id)"
            seen.insert(key)
            guard stamps[key] != stamp else { continue }
            rows.append(Row(kind: "record", id: record.id, stamp: stamp, own: record.title, more: ""))
        }

        let gone = stamps.keys.filter { !seen.contains($0) }
        lock.withLock {
            write(rows, dropping: gone)
            ready = true
        }
    }

    // MARK: SQLite

    /// Opens the database at `path` and makes its tables; false when it can't be read as one.
    private func open(_ path: String) throws -> Bool {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &database, flags, nil) == SQLITE_OK else { return false }
        let schema = """
            CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(
                kind UNINDEXED, id UNINDEXED, own, more, tokenize = 'unicode61 remove_diacritics 2');
            CREATE TABLE IF NOT EXISTS stamps (key TEXT PRIMARY KEY, row INTEGER NOT NULL, stamp TEXT NOT NULL);
            """
        return sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK
    }

    /// Every row's stamp, by its kind and ID.
    private func storedStamps() -> [String: String] {
        var stamps: [String: String] = [:]
        query("SELECT key, stamp FROM stamps", []) { row in
            guard let key = sqlite3_column_text(row, 0), let stamp = sqlite3_column_text(row, 1) else { return }
            stamps[String(cString: key)] = String(cString: stamp)
        }
        return stamps
    }

    /// Writes `rows` in place of what they had, and drops the rows with the keys in `gone`, in one
    /// transaction.
    private func write(_ rows: [Row], dropping gone: [String]) {
        guard !rows.isEmpty || !gone.isEmpty else { return }
        sqlite3_exec(database, "BEGIN", nil, nil, nil)
        for key in gone + rows.map({ "\($0.kind) \($0.id)" }) {
            query("SELECT row FROM stamps WHERE key = ?1", [key]) { row in
                let old = sqlite3_column_int64(row, 0)
                self.run("DELETE FROM words WHERE rowid = ?1", [old])
            }
            run("DELETE FROM stamps WHERE key = ?1", [key])
        }
        for row in rows {
            run("INSERT INTO words (kind, id, own, more) VALUES (?1, ?2, ?3, ?4)", [row.kind, row.id.uuidString, row.own, row.more])
            run(
                "INSERT INTO stamps (key, row, stamp) VALUES (?1, ?2, ?3)", ["\(row.kind) \(row.id)", sqlite3_last_insert_rowid(database), row.stamp])
        }
        if sqlite3_exec(database, "COMMIT", nil, nil, nil) != SQLITE_OK {
            log.error("Couldn't write the search index: \(String(cString: sqlite3_errmsg(self.database)), privacy: .public)")
            sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
        }
    }

    private func run(_ sql: String, _ values: [Any]) {
        query(sql, values) { _ in }
    }

    /// Runs `sql` with `values` bound in order, giving each row it returns to `each`.
    private func query(_ sql: String, _ values: [Any], each: (OpaquePointer) -> Void) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            log.error("Couldn't prepare a search index query: \(String(cString: sqlite3_errmsg(self.database)), privacy: .public)")
            return
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case let text as String: sqlite3_bind_text(statement, position, text, -1, transient)
            case let number as Int64: sqlite3_bind_int64(statement, position, number)
            default: sqlite3_bind_null(statement, position)
            }
        }
        while sqlite3_step(statement) == SQLITE_ROW { each(statement) }
    }
}
