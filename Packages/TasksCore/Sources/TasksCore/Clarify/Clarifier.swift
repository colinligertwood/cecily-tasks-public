import Foundation
import SwiftData

/// Files an item where a `ClarifyOutcome` says, and remembers how it was so the decision can be
/// undone.
public enum Clarifier {
    /// How things were before one decision: the fields of each record it changed, the first the
    /// one it was about, what it made (a new task, more subtasks, a repeat), to be deleted again,
    /// and what it deleted, to be made again.
    public struct Undo: Sendable {
        let before: [(id: RecordID, fields: [String: SyncValue])]
        let made: [RecordID]
        let removed: [(id: RecordID, fields: [String: SyncValue])]
        /// The fields of each record once the decision was made, when they've been taken
        /// (`settled(in:)`). Undoing then puts back only the fields the decision changed that are
        /// still as it left them. Without them, it puts back every field.
        let after: [RecordID: [String: SyncValue]]?
        /// The title before, of the item or project it was about, for saying what's undone.
        public let title: String

        init(
            before: [(id: RecordID, fields: [String: SyncValue])], made: [RecordID] = [],
            removed: [(id: RecordID, fields: [String: SyncValue])] = [], after: [RecordID: [String: SyncValue]]? = nil, title: String
        ) {
            self.before = before
            self.made = made
            self.removed = removed
            self.after = after
            self.title = title
        }

        /// How `records` are now, the first the one the decision is about, with everything under
        /// each item, which a decision can change with it (`NoteTree`).
        public init(_ records: [any SyncModel], made: [RecordID] = [], title: String) {
            var seen: Set<RecordID> = []
            var all: [any SyncModel] = []
            for record in records {
                let under: [any SyncModel] = (record as? Item)?.descendants ?? []
                for one in [record] + under where seen.insert(one.recordID).inserted { all.append(one) }
            }
            self.init(before: all.map { ($0.recordID, $0.syncFields()) }, made: made, title: title)
        }

        /// How the records this undo would put back are now, to put them back to after it's undone.
        /// Nil when the decision changed records and also made or deleted some, or one of them has
        /// gone. For a decision that only made or deleted records, the undo that deletes again
        /// what undoing it makes, and makes again what it deletes.
        @MainActor
        public func current(in context: ModelContext) -> Undo? {
            if before.isEmpty {
                let deleting = made.compactMap { id in Clarifier.find(id, in: context).map { (id: id, fields: $0.syncFields()) } }
                return Undo(before: [], made: removed.map(\.id), removed: deleting, title: title)
            }
            guard made.isEmpty, removed.isEmpty else { return nil }
            let records = before.compactMap { Clarifier.find($0.id, in: context) }
            guard records.count == before.count else { return nil }
            return Undo(records, title: title)
        }

        /// This undo with how its records are now, once the decision is made.
        @MainActor
        public func settled(in context: ModelContext) -> Undo {
            var after: [RecordID: [String: SyncValue]] = [:]
            for (id, _) in before {
                if let record = Clarifier.find(id, in: context) { after[id] = record.syncFields() }
            }
            return Undo(before: before, made: made, removed: removed, after: after, title: title)
        }

        /// The fields to put back on the record with `id`, which has `now`: those the decision
        /// changed and nothing has changed since, or every field when how it was left isn't known.
        func fieldsToPutBack(_ id: RecordID, before: [String: SyncValue], now: [String: SyncValue]) -> [String: SyncValue] {
            guard let after else { return before }
            guard let left = after[id] else { return [:] }
            return before.filter { name, value in
                name != "modifiedAt" && value != left[name] && now[name] == left[name]
            }
        }
    }

    /// Applies the outcome to `item` in its context, without saving.
    @MainActor
    @discardableResult
    public static func file(_ item: Item, _ outcome: ClarifyOutcome, today: LocalDate, calendar: Calendar = .current) -> Undo {
        guard let context = item.modelContext else { preconditionFailure("The item isn't in a context") }
        let records: [any SyncModel] = [item] + [item.repeatRule].compactMap { $0 }
        let undo = Undo(records, title: item.title)
        var made: [RecordID] = []
        let now = Date.now
        let wasNote = item.bucket == .reference

        if let title = outcome.title, !title.isEmpty { item.title = title }
        switch outcome.project {
        case .existing(let id):
            item.setProject(try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first, at: now)
        case .new(let title, let moreActions):
            let project = Item(title: title, bucket: .action)
            project.sortOrder = NewRecord.topOrder(in: context)
            context.insert(project)
            made.append(project.recordID)
            item.parent = project
            for (index, action) in moreActions.enumerated() where !action.trimmingCharacters(in: .whitespaces).isEmpty {
                let next = Item(title: action.trimmingCharacters(in: .whitespaces), bucket: .action)
                next.source = item.source
                next.sortOrder = Double(index + 1)
                context.insert(next)
                next.parent = project
                made.append(next.recordID)
            }
        case nil:
            break
        }

        if item.isTrashed, outcome.destination != .trash {
            item.bucket = item.bucket
            item.trashedAt = nil
        }
        switch outcome.destination {
        case .trash:
            if !item.isTrashed { item.trashedAt = now }
        case .someday:
            item.bucket = .someday
            item.takeOffDates()
        case .reference:
            item.bucket = .reference
        case .doneNow:
            item.bucket = .action
            item.status = .done
            item.completedAt = now
        case .waiting(let person, let followUp):
            item.bucket = .action
            if !person.isEmpty { item.waitingOn = person }
            item.followUpDate = followUp?.storedDate
        case .scheduled(let date, let time):
            item.bucket = .action
            item.waitingOn = nil
            item.scheduledDate = date.storedDate
            item.scheduledTime = time.map { date.date(in: calendar, hour: $0 / 60, minute: $0 % 60) }
        case .action:
            item.bucket = .action
            item.waitingOn = nil
        }

        if let ids = outcome.contexts {
            let contexts = (try? context.fetch(FetchDescriptor<Context>())) ?? []
            item.contexts = ids.compactMap { id in contexts.first { $0.id == id } }
        }
        if let estimate = outcome.timeEstimate { item.timeEstimate = estimate }
        if let energy = outcome.energy { item.energy = energy }
        if let due = outcome.dueDate { item.dueDate = due.storedDate }
        if let hide = outcome.hideUntil { item.hideUntil = hide.storedDate }
        if let area = outcome.area {
            item.area = try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == area })).first
        }
        if let rule = outcome.repeatRule {
            if let existing = item.repeatRule {
                existing.rule = rule
                existing.modifiedAt = now
            } else {
                let repetition = Repetition()
                repetition.rule = rule
                context.insert(repetition)
                item.repeatRule = repetition
                made.append(repetition.recordID)
            }
        }
        item.modifiedAt = now
        NoteTree.moved(item, wasNote: wasNote, at: now)
        return Undo(before: undo.before, made: made, title: undo.title)
    }

    /// Puts things back as they were before the decision, without saving, leaving what's been
    /// changed since. False if what it was about has gone meanwhile (deleted on another device,
    /// say).
    @MainActor
    @discardableResult
    public static func undo(_ undo: Undo, in context: ModelContext) -> Bool {
        let records = undo.before.map { find($0.id, in: context) }
        if let first = records.first, first == nil { return false }
        if records.isEmpty && undo.made.isEmpty && undo.removed.isEmpty { return false }
        let links = SyncLinks(context: context)
        // Records are put back before what was made is deleted, so deleting a project made by the
        // decision doesn't delete the items it was given.
        for (record, before) in zip(records, undo.before) {
            guard let record else { continue }
            let fields = undo.fieldsToPutBack(before.id, before: before.fields, now: record.syncFields())
            guard !fields.isEmpty else { continue }
            record.apply(ServerRecord(id: before.id, tag: nil, fields: fields), links)
            record.modifiedAt = .now
        }
        for made in undo.made {
            switch made.type {
            case Item.recordType: delete(Item.self, made.name, in: context)
            case Repetition.recordType: delete(Repetition.self, made.name, in: context)
            case Area.recordType: delete(Area.self, made.name, in: context)
            case Context.recordType: delete(Context.self, made.name, in: context)
            case Raising.recordType: delete(Raising.self, made.name, in: context)
            case JournalEntry.recordType: delete(JournalEntry.self, made.name, in: context)
            default: break
            }
        }
        for removed in undo.removed {
            if let model = SyncModels.byType[removed.id.type] { restore(model, removed.id, removed.fields, links: links) }
        }
        return true
    }

    @MainActor
    static func find(_ id: RecordID, in context: ModelContext) -> (any SyncModel)? {
        guard let uuid = UUID(uuidString: id.name) else { return nil }
        switch id.type {
        case Item.recordType: return try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == uuid })).first
        case Repetition.recordType: return try? context.fetch(FetchDescriptor<Repetition>(predicate: #Predicate { $0.id == uuid })).first
        case Context.recordType: return try? context.fetch(FetchDescriptor<Context>(predicate: #Predicate { $0.id == uuid })).first
        case Raising.recordType: return try? context.fetch(FetchDescriptor<Raising>(predicate: #Predicate { $0.id == uuid })).first
        case JournalEntry.recordType: return try? context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.id == uuid })).first
        default: return nil
        }
    }

    /// Makes the record with `id` again with `fields`, unless it's there.
    @MainActor
    private static func restore<T: SyncModel>(_ type: T.Type, _ id: RecordID, _ fields: [String: SyncValue], links: SyncLinks) {
        guard links.object(T.self, id.name) == nil else { return }
        let record = ServerRecord(id: id, tag: nil, fields: fields)
        let object = T.make(from: record)
        links.context.insert(object)
        object.apply(record, links)
        object.modifiedAt = .now
        links.register(object)
    }

    @MainActor
    private static func delete<T: SyncModel>(_ type: T.Type, _ name: String, in context: ModelContext) {
        guard let id = UUID(uuidString: name), let object = try? context.fetch(FetchDescriptor<T>()).first(where: { $0.id == id }) else { return }
        context.delete(object)
    }
}
