import Foundation
import SwiftData

/// An entry in a journal: an update written about an item, or about the day itself, or a change
/// to an item, logged as it was made with what each changed detail was set to. It holds the
/// item's ID and title rather than the item, so it's kept after the item is deleted for good.
@Model
public final class JournalEntry {
    @Attribute(.preserveValueOnDeletion) public var id: UUID = UUID()
    public var createdAt: Date = Date.now
    public var modifiedAt: Date = Date.now

    /// The item it's about; nil for an entry about the day itself.
    public var itemID: UUID?
    /// The item's title when the entry was made.
    public var itemTitle: String = ""
    /// The task the item was under then.
    public var taskID: UUID?
    /// When it was written, or when the change was made.
    public var at: Date?
    /// The day, as a date-only field is stored (`LocalDate.storedDate`).
    public var day: Date?
    /// The device it was made on.
    public var device: String = ""
    /// `Kind`'s raw value.
    public var kindRaw: String = Kind.written.rawValue
    /// What was written, as typed (Markdown).
    public var text: String = ""
    /// What changed, as `ItemDay.Change` raw values, each once.
    public var changesRaw: [String] = []
    /// What each changed detail was set to: `[String: JournalValue]`, keyed by `ItemDay.Change`
    /// raw values, as JSON.
    public var valuesJSON: String?

    public init() {}

    public enum Kind: String, Sendable, CaseIterable {
        /// Typed in.
        case written
        /// Made by the app as an item changed.
        case logged
    }

    public var kind: Kind {
        get { Kind(rawValue: kindRaw) ?? .written }
        set { kindRaw = newValue.rawValue }
    }

    public var localDay: LocalDate? {
        get { day.map(LocalDate.init(day:)) }
        set { day = newValue?.storedDate }
    }

    /// What changed. Raw values this version doesn't know are left out.
    public var changes: [ItemDay.Change] {
        get { changesRaw.compactMap(ItemDay.Change.init) }
        set {
            var seen: Set<ItemDay.Change> = []
            changesRaw = newValue.filter { seen.insert($0).inserted }.map(\.rawValue)
        }
    }

    /// What each changed detail was set to. Keys this version doesn't know are left out.
    public var values: [ItemDay.Change: JournalValue] {
        get {
            guard let data = valuesJSON?.data(using: .utf8),
                let decoded = try? JSONDecoder.journal.decode([String: JournalValue].self, from: data)
            else { return [:] }
            return Dictionary(uniqueKeysWithValues: decoded.compactMap { key, value in ItemDay.Change(rawValue: key).map { ($0, value) } })
        }
        set {
            guard !newValue.isEmpty else {
                valuesJSON = nil
                return
            }
            let keyed = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value) })
            valuesJSON = (try? JSONEncoder.journal.encode(keyed)).flatMap { String(data: $0, encoding: .utf8) }
        }
    }
}

/// What a detail was set to when a journal logged it changing. A value with nothing in it is a
/// detail that was cleared.
public struct JournalValue: Codable, Hashable, Sendable {
    /// A name, a title, a list or a detail's raw value.
    public var text: String?
    /// Several names.
    public var texts: [String]?
    public var day: LocalDate?
    /// A time of day, as a moment on `day`.
    public var time: Date?
    public var rule: RepeatRule?
    /// Whether it's on: one at a time, linked to an event, raised at a meeting.
    public var flag: Bool?

    public init(text: String? = nil, texts: [String]? = nil, day: LocalDate? = nil, time: Date? = nil, rule: RepeatRule? = nil, flag: Bool? = nil) {
        self.text = text
        self.texts = texts
        self.day = day
        self.time = time
        self.rule = rule
        self.flag = flag
    }

    /// A detail that was cleared.
    public static let cleared = JournalValue()

    public var isCleared: Bool { self == .cleared }
}

extension JSONEncoder {
    /// Encodes a journal's values, with its keys in order and dates as ISO 8601.
    static var journal: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var journal: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
