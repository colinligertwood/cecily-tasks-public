import Foundation
import SwiftData

/// Adds captured text to the Inbox: one item per line, with what its tokens name.
public enum Capture {
    /// The projects, contexts and meetings in the store, for the parser to recognise.
    public static func vocabulary(in context: ModelContext) -> CaptureVocabulary {
        let contexts = (try? context.fetch(FetchDescriptor<Context>())) ?? []
        return CaptureVocabulary(
            projects: openProjects(in: context).map(\.title),
            contexts: contexts.filter { !$0.isHidden }.map(\.name),
            meetings: Raisings.meetings(in: context).map(\.title))
    }

    /// The items in Actions, on Someday or in Reference that captures can be put under: open tasks
    /// with subtasks, and items linked to a calendar event.
    public static func openProjects(in context: ModelContext) -> [Item] {
        let open = ItemStatus.open.rawValue
        let items = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.statusRaw == open }))) ?? []
        return items.filter { $0.takesSubtasks && [.action, .someday, .reference].contains($0.bucket) }
    }

    /// Parses `text` and inserts its items into `context`, in `bucket` (the Inbox unless it's
    /// given) and in the area with the `area` ID if there is one, without saving. `scheduled` is
    /// the day for items whose text doesn't give one. Each detail the text doesn't give takes its
    /// default from the settings (`RequiredDetails`).
    @discardableResult
    public static func add(
        _ text: String, source: ItemSource, today: LocalDate, area: UUID? = nil, bucket: Bucket = .inbox, scheduled: LocalDate? = nil,
        in context: ModelContext
    ) -> [Item] {
        let drafts = CaptureParser.parse(text, today: today, vocabulary: vocabulary(in: context))
        let projects = openProjects(in: context)
        let meetings = Raisings.meetings(in: context)
        let contexts = (try? context.fetch(FetchDescriptor<Context>())) ?? []
        let area = area.flatMap { id in try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == id })).first }
        let base = Date.now
        let top = NewRecord.topOrder(in: context)
        let required = RequiredDetails.current(in: context)
        return drafts.enumerated().map { index, draft in
            let item = Item(title: draft.title, bucket: bucket)
            item.createdAt = base.addingTimeInterval(Double(index) * 0.001)
            // At the top of their list, in the order the lines were written.
            item.sortOrder = top - Double(drafts.count - 1 - index)
            item.modifiedAt = item.createdAt
            item.source = source
            item.dueDate = draft.dueDate?.storedDate
            item.scheduledDate = (draft.scheduledDate ?? scheduled)?.storedDate
            context.insert(item)
            item.area = area
            item.parent = draft.project.flatMap { name in projects.first { $0.title == name } }
            NoteTree.settle([item], at: nil)
            item.contexts = draft.contexts.compactMap { name in contexts.first { $0.name == name } }
            Raisings.raise(item, at: draft.meetings.compactMap { name in meetings.first { $0.title == name } }, in: context)
            if let rule = draft.repeatRule {
                let repetition = Repetition()
                repetition.rule = rule
                repetition.naturalText = draft.repeatText ?? ""
                context.insert(repetition)
                item.repeatRule = repetition
            }
            required.applyDefaults(to: item, at: item.createdAt)
            return item
        }
    }
}

/// A detail of quick entry's item: left to its first line's tokens, or the list's area for the
/// area, or chosen, as none or as a value.
public enum CaptureChoice<Value: Equatable & Sendable>: Equatable, Sendable {
    case unchosen
    case chosen(Value?)

    /// The value chosen, or else `otherwise`.
    public func or(_ otherwise: Value?) -> Value? {
        switch self {
        case .unchosen: otherwise
        case .chosen(let value): value
        }
    }

    /// The value chosen, or else `parsed`, or else the one chosen in `fallback`.
    public func or(_ parsed: Value?, else fallback: CaptureChoice) -> Value? {
        switch self {
        case .unchosen: parsed ?? fallback.or(nil)
        case .chosen(let value): value
        }
    }

    /// This choice, or `fallback` when it's unchosen.
    public func over(_ fallback: CaptureChoice) -> CaptureChoice {
        self == .unchosen ? fallback : self
    }
}

/// What quick entry chooses for its item besides its text. A detail chosen here, as none or as a
/// value, wins over the one its first line's tokens name.
public struct CaptureDetails: Equatable, Sendable {
    /// The list it goes in: the Inbox unless another's chosen.
    public var bucket: CaptureChoice<Bucket> = .unchosen
    /// Who it's waiting for, when it goes in Waiting.
    public var waitingFor: CaptureChoice<String> = .unchosen
    /// Who it's for.
    public var promisedTo: CaptureChoice<[String]> = .unchosen
    public var area: CaptureChoice<UUID> = .unchosen
    public var project: CaptureChoice<UUID> = .unchosen
    /// The meeting it comes from.
    public var fromMeeting: CaptureChoice<UUID> = .unchosen
    /// The meetings to raise it at.
    public var raiseAt: CaptureChoice<[UUID]> = .unchosen
    public var scheduled: CaptureChoice<LocalDate> = .unchosen
    public var due: CaptureChoice<LocalDate> = .unchosen
    /// An `every …` phrase, such as "every 2 weeks".
    public var repeats: CaptureChoice<String> = .unchosen
    public var contexts: CaptureChoice<[UUID]> = .unchosen
    public var timeEstimate: CaptureChoice<TimeEstimate> = .unchosen
    public var energy: CaptureChoice<Energy> = .unchosen

    public init() {}

    /// The details a new item starts with in `bucket`'s list: that list, on `scheduled` if it's
    /// given, with `timeEstimate`, `energy` and `contexts` if they're given.
    public static func list(
        _ bucket: Bucket, scheduled: LocalDate? = nil, timeEstimate: TimeEstimate? = nil, energy: Energy? = nil, contexts: [UUID] = []
    ) -> CaptureDetails {
        var details = CaptureDetails()
        details.bucket = .chosen(bucket)
        if let scheduled { details.scheduled = .chosen(scheduled) }
        if let timeEstimate { details.timeEstimate = .chosen(timeEstimate) }
        if let energy { details.energy = .chosen(energy) }
        if !contexts.isEmpty { details.contexts = .chosen(contexts) }
        return details
    }

    /// The details a new task from `meeting` starts with: in Actions, in the meeting's area, from
    /// the meeting.
    public static func task(from meeting: Item) -> CaptureDetails {
        var details = CaptureDetails()
        details.bucket = .chosen(.action)
        details.area = .chosen(meeting.area?.id)
        details.fromMeeting = .chosen(meeting.id)
        return details
    }

    /// The details a new subtask of `parent` starts with: under it, with a copy of its list, area,
    /// contexts, start day, due date, time and energy, who it's for and who it's waiting for. Under a note in
    /// Reference it's a note, and under one in Waiting it's waiting too.
    public static func subtask(of parent: Item) -> CaptureDetails {
        var details = CaptureDetails()
        details.bucket = .chosen(parent.isWaiting ? .waiting : parent.bucket)
        details.project = .chosen(parent.id)
        details.area = .chosen(parent.area?.id)
        details.contexts = .chosen((parent.contexts ?? []).map(\.id))
        details.scheduled = .chosen(parent.day(.scheduled))
        details.due = .chosen(parent.day(.due))
        details.timeEstimate = .chosen(parent.timeEstimate)
        details.energy = .chosen(parent.energy)
        details.waitingFor = .chosen(parent.waitingOn)
        details.promisedTo = .chosen(parent.promisedTo)
        return details
    }
}

extension Capture {
    /// Quick entry's text as an item: its first line with something in it, and what that line's
    /// tokens name, and the lines after it as notes, without blank lines at either end.
    public static func entry(_ text: String, today: LocalDate, vocabulary: CaptureVocabulary) -> (draft: CaptureDraft, notes: String) {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        guard let first = lines.first else { return (CaptureDraft(title: ""), "") }
        var rest = Array(lines.dropFirst())
        while let line = rest.first, line.trimmingCharacters(in: .whitespaces).isEmpty { rest.removeFirst() }
        while let line = rest.last, line.trimmingCharacters(in: .whitespaces).isEmpty { rest.removeLast() }
        let draft = CaptureParser.parseLine(first.trimmingCharacters(in: .whitespaces), today: today, vocabulary: vocabulary)
        return (draft, rest.joined(separator: "\n"))
    }

    /// Inserts quick entry's item into `context` without saving: its first line the title and the
    /// rest its notes. Each detail is the one chosen in `details`, or else what the first line's
    /// tokens name, or else the one chosen in `defaults`; the area is the one with the `area` ID
    /// when neither chooses one. It goes in the list chosen, the Inbox if none is, at the top, or
    /// under the task chosen, at the end of its subtasks. A task can come from the meeting chosen;
    /// a note takes only the details a note has (`ItemField.ofNotes`). One for Waiting with no one named for it
    /// goes in Actions, to be given who it's waiting for. A detail none of these choose, nor the
    /// `area`, takes its default from the settings (`RequiredDetails`). Nil when the first line
    /// has no title.
    @discardableResult
    public static func add(
        entry text: String, details: CaptureDetails, defaults: CaptureDetails = CaptureDetails(), area: UUID? = nil, source: ItemSource,
        today: LocalDate, in context: ModelContext
    ) -> Item? {
        let (draft, notes) = entry(text, today: today, vocabulary: vocabulary(in: context))
        guard !draft.title.isEmpty else { return nil }
        let bucket = details.bucket.or(nil, else: defaults.bucket) ?? .inbox
        let item = Item(title: draft.title, bucket: bucket)
        item.body = notes
        item.source = source
        item.promisedTo = Item.people(details.promisedTo.or(nil, else: defaults.promisedTo) ?? [])
        if bucket == .waiting { item.waitingOn = details.waitingFor.or(nil, else: defaults.waitingFor).flatMap(NewRecord.trimmed) }
        item.dueDate = details.due.or(draft.dueDate, else: defaults.due)?.storedDate
        item.scheduledDate = details.scheduled.or(draft.scheduledDate, else: defaults.scheduled)?.storedDate
        item.timeEstimate = details.timeEstimate.or(nil, else: defaults.timeEstimate)
        item.energy = details.energy.or(nil, else: defaults.energy)
        context.insert(item)
        if let id = details.area.over(defaults.area).or(area) {
            item.area = try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == id })).first
        }
        let parent = parent(named: draft.project, choice: details.project.over(defaults.project), in: context)
        if let parent {
            item.parent = parent
            item.sortOrder = ((parent.children ?? []).filter { $0.id != item.id }.map(\.sortOrder).max()).map { $0 + 1 } ?? 0
            NoteTree.settle([item], at: nil)
        } else {
            item.sortOrder = NewRecord.topOrder(in: context)
        }
        if let id = details.fromMeeting.or(nil, else: defaults.fromMeeting), item.kind != .note {
            item.fromMeeting = Raisings.meetings(in: context).first { $0.id == id }
        }
        let contexts = (try? context.fetch(FetchDescriptor<Context>())) ?? []
        let named = draft.contexts.compactMap { name in contexts.first { $0.name == name }?.id }
        let chosen = details.contexts.or(named.isEmpty ? nil : named, else: defaults.contexts) ?? []
        item.contexts = chosen.compactMap { id in contexts.first { $0.id == id } }
        let meetings =
            Raisings.meetings(in: context)
            + (details.raiseAt.over(defaults.raiseAt).or(nil) ?? []).compactMap { id in
                try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
            }
        let namedMeetings = draft.meetings.compactMap { name in meetings.first { $0.title == name }?.id }
        let raiseAt = details.raiseAt.or(namedMeetings.isEmpty ? nil : namedMeetings, else: defaults.raiseAt) ?? []
        var seen = Set<UUID>()
        Raisings.raise(item, at: raiseAt.compactMap { id in seen.insert(id).inserted ? meetings.first { $0.id == id } : nil }, in: context)
        if item.kind == .note {
            item.promisedTo = []
            item.dueDate = nil
            item.scheduledDate = nil
            item.timeEstimate = nil
            item.energy = nil
            item.contexts = []
        } else if let repeatText = details.repeats.or(draft.repeatText, else: defaults.repeats),
            let rule = CaptureParser.repeatRule(repeatText, today: today)
        {
            let repetition = Repetition()
            repetition.rule = rule
            repetition.naturalText = repeatText
            context.insert(repetition)
            item.repeatRule = repetition
        }
        var skipping: Set<ItemField> = []
        if details.area.over(defaults.area) != .unchosen { skipping.insert(.area) }
        if details.promisedTo.over(defaults.promisedTo) != .unchosen { skipping.insert(.promisedTo) }
        if details.contexts.over(defaults.contexts) != .unchosen { skipping.insert(.contexts) }
        if details.timeEstimate.over(defaults.timeEstimate) != .unchosen { skipping.insert(.timeEstimate) }
        if details.energy.over(defaults.energy) != .unchosen { skipping.insert(.energy) }
        RequiredDetails.current(in: context).applyDefaults(to: item, skipping: skipping)
        return item
    }

    /// The task quick entry's item goes under: the one chosen, which can be any that can have
    /// another subtask, or else the open task with subtasks that the first line names.
    private static func parent(named name: String?, choice: CaptureChoice<UUID>, in context: ModelContext) -> Item? {
        switch choice {
        case .chosen(nil):
            return nil
        case .chosen(let id?):
            let found = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
            return found.flatMap { $0.takesSubItems ? $0 : nil }
        case .unchosen:
            return name.flatMap { name in openProjects(in: context).first { $0.title == name } }
        }
    }
}
