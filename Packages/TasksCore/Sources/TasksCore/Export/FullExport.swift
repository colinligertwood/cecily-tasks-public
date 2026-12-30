import Foundation
import SwiftData

/// Everything in the store, written to a folder and read back: `Cecily Tasks.json` with every
/// synced record, `Attachments/` with the attachments' files, and a Markdown file for each list
/// and each area (`MarkdownExport`).
///
/// A record's fields are its synced fields, by the names in `SyncMapping`, with references as
/// record names. A file's contents are kept in `Attachments/`, and the record names its path.
public enum FullExport {
    public static let dataFile = "Cecily Tasks.json"
    public static let attachmentsFolder = "Attachments"
    public static let formatVersion = 1

    public enum Failure: LocalizedError, Equatable {
        case notAnExport
        case newerVersion
        case missingFile(String)

        public var errorDescription: String? {
            switch self {
            case .notAnExport: "This folder isn't a backup from Cecily Tasks."
            case .newerVersion: "This backup was made by a newer version of Cecily Tasks."
            case .missingFile(let path): "The backup is missing \(path)."
            }
        }
    }

    /// What `Cecily Tasks.json` holds.
    public struct Contents: Codable, Equatable {
        public var version: Int
        public var exportedAt: Date
        public var records: [Record]
    }

    /// One record: its fields, and the paths of its files within the export's folder.
    public struct Record: Codable, Equatable {
        public var type: String
        public var id: String
        public var fields: [String: SyncValue]
        public var files: [String: String]
    }

    // MARK: Writing

    /// Writes everything in `context` into `folder`, which is made if it's missing.
    public static func write(_ context: ModelContext, to folder: URL, now: Date = .now, calendar: Calendar = .current) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var records: [Record] = []
        for type in SyncModels.all {
            records += try export(type, context: context, folder: folder)
        }
        let contents = Contents(version: formatVersion, exportedAt: now, records: records)
        try encoder.encode(contents).write(to: folder.appending(path: dataFile))
        for (path, text) in try MarkdownExport.files(context, calendar: calendar) {
            let url = folder.appending(path: path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }

    private static func export<T: SyncModel>(_ type: T.Type, context: ModelContext, folder: URL) throws -> [Record] {
        let objects = try context.fetch(FetchDescriptor<T>()).sorted { $0.recordName < $1.recordName }
        return try objects.map { object in
            var fields: [String: SyncValue] = [:]
            var files: [String: String] = [:]
            for field in T.fields {
                let value = field.get(object)
                guard field.isAsset else {
                    fields[field.name] = value
                    continue
                }
                guard let data = value.dataValue else { continue }
                let path = filePath(for: object, field: field.name)
                let url = folder.appending(path: path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
                files[field.name] = path
            }
            return Record(type: T.recordType, id: object.recordName, fields: fields, files: files)
        }
    }

    /// `Attachments/<id>/<filename>` for an attachment's file, and `Attachments/<id>/<field>` for
    /// anything else. A filename that's the name of another of its record's files, in any case,
    /// starts with "file " so the two don't share a path.
    private static func filePath(for object: some SyncModel, field: String) -> String {
        var name = field
        if let attachment = object as? Attachment, field == "data" {
            name = safeFilename(attachment.filename)
            if Attachment.assetFields.contains(where: { $0 != field && $0.caseInsensitiveCompare(name) == .orderedSame }) {
                name = "file " + name
            }
        }
        return "\(attachmentsFolder)/\(object.recordName)/\(name)"
    }

    /// The most bytes a filename made here has, under the 255 file systems allow, leaving room
    /// for an extension added to it.
    static let longestFilename = 240

    /// `name` with nothing in it that a file system would read as a folder or refuse, shortened
    /// before its extension when it's too long.
    public static func safeFilename(_ name: String) -> String {
        let cleaned = name.replacing(/[\/:\\\u{0}]/, with: "-").trimmingCharacters(in: .whitespaces)
        let named = cleaned.isEmpty || cleaned.hasPrefix(".") ? "file" + cleaned : cleaned
        guard named.utf8.count > longestFilename else { return named }
        let dot = named.lastIndex(of: ".").map { named.distance(from: $0, to: named.endIndex) <= 16 ? $0 : named.endIndex } ?? named.endIndex
        let ending = String(named[dot...])
        var stem = String(named[..<dot])
        while !stem.isEmpty, stem.utf8.count + ending.utf8.count > longestFilename { stem.removeLast() }
        return stem + ending
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    // MARK: Restoring

    /// Makes the store in `context` match the export in `folder`, and saves it: each record in the
    /// export takes the place of the one with its record name, or is added, keeping its id, dates
    /// and `modifiedAt`, and every record that isn't in the export is deleted, except the settings
    /// and the built-in contexts. Nothing changes when the export can't be read whole. The
    /// history's recorder copies every item's notes again the next time it records.
    public static func restore(from folder: URL, into context: ModelContext) throws {
        let contents = try read(folder)
        let records = try contents.records.sorted { order($0) < order($1) }.map { record in
            var fields = record.fields
            for (field, path) in record.files {
                guard let data = try? Data(contentsOf: folder.appending(path: path)) else { throw Failure.missingFile(path) }
                fields[field] = .data(data)
            }
            return (record, fields)
        }
        let kept = Set(records.map { "\($0.0.type)/\($0.0.id)" })
        for type in SyncModels.all { try deleteRecords(of: type, except: kept, in: context) }
        let links = SyncLinks(context: context)
        var objects: [(any SyncModel, Record, [String: SyncValue])] = []
        for (record, fields) in records {
            guard let type = SyncModels.byType[record.type] else { continue }
            objects.append((object(type, record.id, links: links), record, fields))
        }
        for (object, record, fields) in objects {
            replace(object, ServerRecord(id: RecordID(type: record.type, name: record.id), tag: nil, fields: fields), links: links)
        }
        for state in try context.fetch(FetchDescriptor<HistoryState>()) { state.notesCopied = false }
        try context.save()
    }

    /// Deletes the records of `type` whose type and record name aren't in `kept`, except the
    /// settings and the built-in contexts.
    private static func deleteRecords<T: SyncModel>(of type: T.Type, except kept: Set<String>, in context: ModelContext) throws {
        guard T.self != AppSettings.self else { return }
        for object in try context.fetch(FetchDescriptor<T>()) where !kept.contains("\(T.recordType)/\(object.recordName)") {
            if let builtIn = object as? Context, builtIn.isBuiltIn { continue }
            context.delete(object)
        }
    }

    /// How many items, areas and contexts there are: in a store, or in an export.
    public struct Counts: Equatable, Sendable {
        public var items: Int
        public var areas: Int
        public var contexts: Int

        public init(items: Int, areas: Int, contexts: Int) {
            self.items = items
            self.areas = areas
            self.contexts = contexts
        }

        /// "214 items, 6 areas, and 9 contexts".
        public var description: String {
            func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }
            return "\(count(items, "item")), \(count(areas, "area")), and \(count(contexts, "context"))"
        }
    }

    /// The store's items, areas and contexts, the built-in contexts left out.
    public static func counts(in context: ModelContext) throws -> Counts {
        Counts(
            items: try context.fetchCount(FetchDescriptor<Item>()), areas: try context.fetchCount(FetchDescriptor<Area>()),
            contexts: try context.fetch(FetchDescriptor<Context>()).count { !$0.isBuiltIn })
    }

    /// The export's items, areas and contexts, the built-in contexts left out.
    public static func counts(in contents: Contents) -> Counts {
        func count(_ type: any SyncModel.Type) -> Int { contents.records.count { $0.type == type.recordType } }
        let builtIn = contents.records.count { $0.type == Context.recordType && $0.fields["isBuiltIn"]?.boolValue == true }
        return Counts(items: count(Item.self), areas: count(Area.self), contexts: count(Context.self) - builtIn)
    }

    /// The contents of the export in `folder`.
    public static func read(_ folder: URL) throws -> Contents {
        guard let data = try? Data(contentsOf: folder.appending(path: dataFile)) else { throw Failure.notAnExport }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let contents = try? decoder.decode(Contents.self, from: data) else { throw Failure.notAnExport }
        guard contents.version <= formatVersion else { throw Failure.newerVersion }
        return contents
    }

    private static func order(_ record: Record) -> Int {
        SyncModels.byType[record.type]?.applyOrder ?? .max
    }

    /// The object already in the store with this record name, or a new one, inserted.
    private static func object<T: SyncModel>(_ type: T.Type, _ name: String, links: SyncLinks) -> any SyncModel {
        if let existing = links.object(T.self, name) { return existing }
        let object = T.make(from: ServerRecord(id: RecordID(type: T.recordType, name: name), tag: nil, fields: [:]))
        links.context.insert(object)
        links.register(object)
        return object
    }

    private static func replace<T: SyncModel>(_ object: T, _ record: ServerRecord, links: SyncLinks) {
        object.replace(with: record, links)
    }
}
