import Foundation
import SwiftData

/// How far this device has recorded the store's saves, and the name its records give the
/// device. Kept in the store, and not synced.
@Model
public final class HistoryState {
    /// Names this device in the `ItemDay` records it makes.
    public var device: String = UUID().uuidString
    /// Encoded `DefaultHistoryToken`: the saves have been recorded up to here.
    public var token: Data?
    /// Whether the notes of every item have been copied, as a start to compare later days' with.
    public var notesCopied: Bool = false

    public init() {}
}

/// Records what this device's saves changed in each item, from the store's change history, in
/// one `ItemDay` for each item on each day, and in a logged `JournalEntry` for each save that
/// changed it. Sync's writes, the app's upkeep and the recorder's own saves are left out; what
/// the share extension saves is recorded, as it's something captured.
public enum HistoryRecorder {
    /// The author of the recorder's own saves.
    public static let author = "tasks-history"
    /// The author of saves the app makes by itself: restoring a backup, the upkeep when the store
    /// opens, and deleting what's been in the Trash for 30 days.
    public static let upkeep = "tasks-upkeep"

    /// Whether saves by `author` are recorded.
    static func records(_ author: String?) -> Bool {
        author == nil || author == OutsideSaves.author
    }

    /// Records what's been saved since the last time, on the days the store's day boundary puts
    /// the saves in, in `calendar`'s time zone, and saves only when that changes a record or it's
    /// read past `readPast` saves. The first time, it starts from the saves after now, as it does
    /// when the store no longer has its history back to where it last read. The first time it
    /// runs on a store, and then, it copies every item's notes (`copyNotes`). The number of
    /// records made or changed.
    @MainActor
    @discardableResult
    public static func record(in container: ModelContainer, calendar: Calendar = .current, now: Date = .now) throws -> Int {
        let context = ModelContext(container)
        context.author = author
        let minutes = try context.fetch(FetchDescriptor<AppSettings>()).first?.dayBoundaryTime
        let boundary = DayBoundary(minutes: minutes ?? 4 * 60)
        guard let state = try context.fetch(FetchDescriptor<HistoryState>()).first else {
            let state = HistoryState()
            state.token = try context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).last.map { try JSONEncoder().encode($0.token) }
            context.insert(state)
            let copied = try copyNotes(in: context, device: state.device, boundary: boundary, calendar: calendar, now: now)
            state.notesCopied = true
            try context.save()
            return copied
        }
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        if let token = state.token.flatMap({ try? JSONDecoder().decode(DefaultHistoryToken.self, from: $0) }) {
            descriptor.predicate = #Predicate { $0.token > token }
        }
        let history: [DefaultHistoryTransaction]
        do {
            history = try context.fetchHistory(descriptor)
        } catch let error as SwiftDataError where error == .historyTokenExpired {
            // The store no longer has its history back to where this device last read, so what
            // was saved since can't be known: it records from the latest save, and copies every
            // item's notes again, as when it starts.
            state.token = try context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).last.map { try JSONEncoder().encode($0.token) }
            state.notesCopied = false
            try context.save()
            return 0
        }
        var copied = 0
        if !state.notesCopied {
            copied = try copyNotes(in: context, device: state.device, boundary: boundary, calendar: calendar, now: now)
            state.notesCopied = true
        }
        guard let last = history.last else {
            if context.hasChanges { try context.save() }
            return copied
        }
        var days = DayChanges(context: context, boundary: boundary, calendar: calendar, history: history)
        for transaction in history where records(transaction.author) {
            days.gather(transaction)
        }
        let written = try days.write(device: state.device, now: now) + copied
        guard written > 0 || history.count >= readPast || context.hasChanges else { return 0 }
        state.token = try JSONEncoder().encode(last.token)
        try context.save()
        return written
    }

    /// Makes a copy of the notes of every item that has some, as they are now, as an `ItemDay`
    /// with no changes (`ItemDay.isCopy`), so the first day after now that an item's notes change
    /// has something to be compared with. The number of copies made.
    @MainActor
    static func copyNotes(in context: ModelContext, device: String, boundary: DayBoundary, calendar: Calendar, now: Date) throws -> Int {
        let items = try context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.body != "" }))
        let day = boundary.day(at: now, in: calendar)
        let ids = items.map { ItemDay.copyID(item: $0.id, day: day, device: device) }
        let made = Dictionary(
            try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { ids.contains($0.id) })).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        for (item, id) in zip(items, ids) {
            let copy = made[id] ?? ItemDay()
            copy.id = id
            copy.itemID = item.id
            copy.localDay = day
            copy.device = device
            copy.firstChangeAt = now
            copy.lastChangeAt = now
            copy.title = item.title
            copy.list = item.list
            copy.areaName = (item.area ?? item.parent?.area)?.name
            copy.taskTitle = item.parent?.title
            copy.notes = item.body
            copy.createdAt = now
            copy.modifiedAt = now
            if made[id] == nil { context.insert(copy) }
        }
        return items.count
    }

    /// How many saves it reads past, none of them changing a record, before it notes how far it's
    /// read, so saves it leaves out don't each make a save of their own.
    static let readPast = 100
}

extension ModelContext {
    /// Runs `work` with the context's saves named as the app's own upkeep, then names them as
    /// they were before.
    public func asUpkeep<T>(_ work: () throws -> T) rethrows -> T {
        let named = author
        author = HistoryRecorder.upkeep
        defer { author = named }
        return try work()
    }
}

/// The changes saves made to each item on each day, gathered for writing to its `ItemDay`.
@MainActor
private struct DayChanges {
    struct Key: Hashable {
        let item: UUID
        let day: LocalDate
    }

    struct Gathered {
        /// The item, while it's in the store.
        var item: Item?
        var changes: [ItemDay.Change] = []
        var first: Date
        var last: Date
        var raisedAt: [String] = []
        var noLongerRaisedAt: [String] = []
    }

    /// What one save changed in one item, for its logged journal entry.
    struct Edit {
        let item: UUID
        let day: LocalDate
        let at: Date
        var changes: [ItemDay.Change] = []
        var raisedAt: [String] = []
        var noLongerRaisedAt: [String] = []
    }

    struct EditKey: Hashable {
        let item: UUID
        let at: Date
    }

    let context: ModelContext
    let boundary: DayBoundary
    let calendar: Calendar
    /// Records deleted by any of the saves, whose objects can't be read.
    let deleted: Set<PersistentIdentifier>
    private(set) var gathered: [Key: Gathered] = [:]
    private var order: [Key] = []
    private(set) var edits: [Edit] = []
    private var editIndex: [EditKey: Int] = [:]
    /// The items changed, while they're in the store.
    private var items: [UUID: Item] = [:]
    /// The items one of the saves deleted.
    private var deletedItems: Set<UUID> = []

    init(context: ModelContext, boundary: DayBoundary, calendar: Calendar, history: [DefaultHistoryTransaction]) {
        self.context = context
        self.boundary = boundary
        self.calendar = calendar
        deleted = Set(
            history.flatMap(\.changes).compactMap { change in
                if case .delete(let delete) = change { delete.changedPersistentIdentifier } else { nil }
            })
    }

    /// Notes what `transaction` changed in each item.
    mutating func gather(_ transaction: DefaultHistoryTransaction) {
        let day = boundary.day(at: transaction.timestamp, in: calendar)
        let inserted = transaction.changes.compactMap { change -> Item? in
            guard case .insert(let insert) = change else { return nil }
            return item(insert.changedPersistentIdentifier)
        }
        let updated = transaction.changes.compactMap { change -> (Item, [AnyKeyPath])? in
            guard case .update(let update) = change, let changed = update as? DefaultHistoryUpdate<Item>,
                let item = item(changed.changedPersistentIdentifier)
            else { return nil }
            return (item, changed.updatedAttributes.map { $0 as AnyKeyPath })
        }
        let insertedIDs = Set(inserted.map(\.id))
        let copies = Set(updated.map(\.0.nextCopyID)).intersection(insertedIDs)
        func isCopy(_ item: Item) -> Bool {
            copies.contains(item.id) || item.ancestors.contains { copies.contains($0.id) }
        }

        for item in inserted where !isCopy(item) {
            note([.made] + (item.body.isEmpty ? [] : [.notes]), to: item, on: day, at: transaction.timestamp)
        }
        for (item, attributes) in updated where !isCopy(item) {
            var changes = attributes.compactMap { Self.change(of: item, from: $0) }
            if copies.contains(item.nextCopyID) { changes.removeAll { $0 == .repeats || $0 == .raiseAt } }
            note(changes, to: item, on: day, at: transaction.timestamp)
        }
        for change in transaction.changes {
            switch change {
            case .update(let update):
                if let raising = update as? DefaultHistoryUpdate<Raising>,
                    raising.updatedAttributes.contains(where: { ($0 as AnyKeyPath) == \Raising.raisedAt as AnyKeyPath })
                {
                    raised(raising.changedPersistentIdentifier, on: day, at: transaction.timestamp, isCopy: isCopy)
                } else if let repetition = update as? DefaultHistoryUpdate<Repetition>,
                    let rule: Repetition = live(repetition.changedPersistentIdentifier), let item = rule.item,
                    !deleted.contains(item.persistentModelID),
                    !isCopy(item)
                {
                    note([.repeats], to: item, on: day, at: transaction.timestamp)
                }
            case .delete(let delete):
                if let item = delete as? DefaultHistoryDelete<Item>, let id = item.tombstone[\Item.id] as? UUID {
                    note([.deleted], toItemWith: id, on: day, at: transaction.timestamp)
                }
            default:
                break
            }
        }
    }

    /// Writes what was gathered to each item's record for its day from `device`. An item deleted
    /// with no record that day takes its title and where it was from its latest record; with
    /// none, it's left out, as are changes to an item's place in its list alone.
    mutating func write(device: String, now: Date) throws -> Int {
        let ids = order.map { ItemDay.id(item: $0.item, day: $0.day, device: device) }
        let existing = Dictionary(
            try context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { ids.contains($0.id) })).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        var written = 0
        for (key, id) in zip(order, ids) {
            guard let changes = gathered[key] else { continue }
            let before = existing[id]?.meetings ?? []
            let meetings = before.filter { !changes.noLongerRaisedAt.contains($0) } + changes.raisedAt.filter { !before.contains($0) }
            let made = meetings.isEmpty ? changes.changes.filter { $0 != .raised } : changes.changes
            let record: ItemDay
            if let found = existing[id] {
                record = found
            } else {
                guard !made.isEmpty, made != [.order] else { continue }
                record = ItemDay()
                record.id = id
                record.itemID = key.item
                record.localDay = key.day
                record.device = device
                if changes.item == nil {
                    guard let latest = try latest(of: key.item) else { continue }
                    record.title = latest.title
                    record.listRaw = latest.listRaw
                    record.areaName = latest.areaName
                    record.taskTitle = latest.taskTitle
                }
                context.insert(record)
            }
            record.firstChangeAt = min(record.firstChangeAt ?? changes.first, changes.first)
            record.lastChangeAt = max(record.lastChangeAt ?? changes.last, changes.last)
            for change in made { record.note(change) }
            record.meetings = meetings
            if meetings.isEmpty { record.changesRaw.removeAll { $0 == ItemDay.Change.raised.rawValue } }
            if let item = changes.item {
                record.title = item.title
                record.list = item.list
                record.areaName = (item.area ?? item.parent?.area)?.name
                record.taskTitle = item.parent?.title
                if changes.changes.contains(.notes) { record.notes = item.body }
            }
            record.modifiedAt = now
            written += 1
        }
        return written + (try writeJournal(device: device, now: now))
    }

    /// Writes a logged journal entry for each save that changed an item, with the value each
    /// changed detail has now on the last of these saves to change it. An item deleted takes its
    /// title from its latest record; with none, its entries are left out, as are changes to an
    /// item's place in its list alone.
    private func writeJournal(device: String, now: Date) throws -> Int {
        var lastEdit: [UUID: [ItemDay.Change: Int]] = [:]
        for (index, edit) in edits.enumerated() {
            for change in edit.changes { lastEdit[edit.item, default: [:]][change] = index }
        }
        var written = 0
        for (index, edit) in edits.enumerated() {
            var changes = edit.changes.filter { $0 != .order }
            if edit.raisedAt.isEmpty && edit.noLongerRaisedAt.isEmpty { changes.removeAll { $0 == .raised } }
            guard !changes.isEmpty else { continue }
            let entry = JournalEntry()
            var values: [ItemDay.Change: JournalValue] = [:]
            if let item = items[edit.item] {
                entry.itemTitle = item.title
                entry.taskID = item.parent?.id
                for change in changes where lastEdit[edit.item]?[change] == index {
                    values[change] = JournalValue.of(change, in: item)
                }
            } else {
                guard let latest = try latest(of: edit.item) else { continue }
                entry.itemTitle = latest.title
            }
            if !edit.raisedAt.isEmpty {
                values[.raised] = JournalValue(texts: edit.raisedAt, flag: true)
            } else if !edit.noLongerRaisedAt.isEmpty {
                values[.raised] = JournalValue(texts: edit.noLongerRaisedAt, flag: false)
            }
            entry.kind = .logged
            entry.itemID = edit.item
            entry.at = edit.at
            entry.localDay = edit.day
            entry.device = device
            entry.changes = changes
            entry.values = values
            entry.createdAt = now
            entry.modifiedAt = now
            context.insert(entry)
            written += 1
        }
        return written
    }

    /// The change an update of `attribute` made to `item`, as it is now; nil for what isn't
    /// recorded.
    private static func change(of item: Item, from attribute: AnyKeyPath) -> ItemDay.Change? {
        if attribute == \Item.statusRaw as AnyKeyPath {
            switch item.status {
            case .open: return .reopened
            case .done: return .done
            case .dropped: return .dropped
            }
        }
        if attribute == \Item.trashedAt as AnyKeyPath { return item.trashedAt == nil ? .putBack : .trashed }
        return changes[attribute]
    }

    private static let changes: [AnyKeyPath: ItemDay.Change] = [
        \Item.title: .title, \Item.body: .notes, \Item.bucketRaw: .list, \Item.kindRaw: .list,
        \Item.area: .area, \Item.parent: .task, \Item.children: .subtasks, \Item.contexts: .contexts,
        \Item.scheduledDate: .scheduled, \Item.scheduledTime: .scheduled, \Item.dueDate: .due, \Item.hideUntil: .hideUntil,
        \Item.followUpDate: .followUp, \Item.waitingOn: .waitingFor, \Item.promisedTo: .promisedTo,
        \Item.timeEstimateRaw: .time, \Item.energyRaw: .energy, \Item.repeatRule: .repeats, \Item.isSequential: .oneAtATime,
        \Item.raisings: .raiseAt, \Item.calendarEventID: .event, \Item.fromMeeting: .fromMeeting, \Item.attachments: .attachments,
        \Item.sortOrder: .order,
    ]

    private mutating func raised(_ id: PersistentIdentifier, on day: LocalDate, at time: Date, isCopy: (Item) -> Bool) {
        guard let raising: Raising = live(id), let item = raising.item, let meeting = raising.meeting,
            !deleted.contains(item.persistentModelID), !deleted.contains(meeting.persistentModelID), !isCopy(item)
        else { return }
        note([.raised], to: item, on: day, at: time)
        let key = Key(item: item.id, day: day)
        let edit = editIndex[EditKey(item: item.id, at: time)]
        if raising.raisedAt == nil {
            gathered[key]?.noLongerRaisedAt.append(meeting.title)
            gathered[key]?.raisedAt.removeAll { $0 == meeting.title }
            if let edit { edits[edit].noLongerRaisedAt.append(meeting.title) }
        } else {
            gathered[key]?.raisedAt.append(meeting.title)
            gathered[key]?.noLongerRaisedAt.removeAll { $0 == meeting.title }
            if let edit { edits[edit].raisedAt.append(meeting.title) }
        }
    }

    private mutating func note(_ changes: [ItemDay.Change], to item: Item, on day: LocalDate, at time: Date) {
        note(changes, toItemWith: item.id, on: day, at: time)
        gathered[Key(item: item.id, day: day)]?.item = item
        if !changes.isEmpty && items[item.id] == nil && !deletedItems.contains(item.id) { items[item.id] = item }
    }

    private mutating func note(_ changes: [ItemDay.Change], toItemWith id: UUID, on day: LocalDate, at time: Date) {
        guard !changes.isEmpty else { return }
        let key = Key(item: id, day: day)
        if gathered[key] == nil { order.append(key) }
        var entry = gathered[key] ?? Gathered(first: time, last: time)
        entry.first = min(entry.first, time)
        entry.last = max(entry.last, time)
        let ranked = changes.sorted(by: { Self.rank[$0, default: 0] < Self.rank[$1, default: 0] })
        for change in ranked where !entry.changes.contains(change) {
            entry.changes.append(change)
        }
        if changes.contains(.deleted) {
            entry.item = nil
            items[id] = nil
            deletedItems.insert(id)
        }
        gathered[key] = entry

        let editKey = EditKey(item: id, at: time)
        if editIndex[editKey] == nil {
            editIndex[editKey] = edits.count
            edits.append(Edit(item: id, day: day, at: time))
        }
        if let index = editIndex[editKey] {
            for change in ranked where !edits[index].changes.contains(change) { edits[index].changes.append(change) }
        }
    }

    /// Each change's place in `ItemDay.Change`, the order one save's changes are noted in.
    private static let rank = Dictionary(uniqueKeysWithValues: ItemDay.Change.allCases.enumerated().map { ($1, $0) })

    private static let itemEntity = Schema.entityName(for: Item.self)

    private func item(_ id: PersistentIdentifier) -> Item? {
        id.entityName == Self.itemEntity ? live(id) : nil
    }

    /// The object with `id`, unless one of the saves deleted it.
    private func live<T: PersistentModel>(_ id: PersistentIdentifier) -> T? {
        guard !deleted.contains(id) else { return nil }
        return context.model(for: id) as? T
    }

    /// The item's latest record, from any device.
    private func latest(of item: UUID) throws -> ItemDay? {
        var descriptor = FetchDescriptor<ItemDay>(
            predicate: #Predicate { $0.itemID == item }, sortBy: [SortDescriptor(\.lastChangeAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

extension JournalValue {
    /// What `change` set in `item`, as it is now: nil for a change with nothing to keep, such as
    /// its notes, which its `ItemDay` keeps, or its being done.
    public static func of(_ change: ItemDay.Change, in item: Item) -> JournalValue? {
        func day(_ date: Date?) -> JournalValue { date.map { JournalValue(day: LocalDate(day: $0)) } ?? .cleared }
        func text(_ text: String?) -> JournalValue { text.map { JournalValue(text: $0) } ?? .cleared }
        func texts(_ texts: [String]) -> JournalValue { texts.isEmpty ? .cleared : JournalValue(texts: texts) }
        switch change {
        case .made, .list: return JournalValue(text: item.list.rawValue)
        case .title: return JournalValue(text: item.title)
        case .area: return text(item.area?.name)
        case .task: return text(item.parent?.title)
        case .contexts:
            return texts((item.contexts ?? []).sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }.map(\.name))
        case .scheduled:
            guard let date = item.scheduledDate else { return .cleared }
            return JournalValue(day: LocalDate(day: date), time: item.scheduledTime)
        case .due: return day(item.dueDate)
        case .hideUntil: return day(item.hideUntil)
        case .followUp: return day(item.followUpDate)
        case .waitingFor: return text(item.waitingFor)
        case .promisedTo: return texts(item.promisedTo)
        case .time: return text(item.timeEstimateRaw)
        case .energy: return text(item.energyRaw)
        case .repeats: return item.repeatRule?.rule.map { JournalValue(rule: $0) } ?? .cleared
        case .oneAtATime: return JournalValue(flag: item.isSequential)
        case .raiseAt:
            return texts((item.raisings ?? []).filter { $0.raisedAt == nil }.compactMap(\.meeting?.title))
        case .event: return JournalValue(flag: item.calendarEventID != nil)
        case .fromMeeting: return text(item.fromMeeting?.title)
        case .attachments: return texts((item.attachments ?? []).map(\.filename).sorted())
        case .notes, .subtasks, .order, .done, .reopened, .dropped, .raised, .trashed, .putBack, .deleted: return nil
        }
    }
}
