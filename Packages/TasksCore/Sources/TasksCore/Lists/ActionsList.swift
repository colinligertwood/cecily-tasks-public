import Foundation

/// How Actions groups its items.
public enum ActionsGrouping: String, CaseIterable, Sendable {
    case context
    case project
    case area
    case person
    case none
}

/// What narrows the lists still to plan: words an item has to have in its title, notes or
/// attachments' names, the most time it may take, the most energy it may need, whether it's due
/// within a week, and a context it can be done in. An item without an estimate, energy or that
/// context is left out by that filter.
public struct ActionsFilter: Hashable, Sendable {
    public var time: TimeEstimate?
    public var energy: Energy?
    public var dueSoon = false
    /// The ID of the context an action has to be in.
    public var context: UUID?
    /// The words an item has to have, each the start of one of its words, as search finds them.
    public var words = ""
    /// The items a `SearchIndex` found with `words` in their own words, by ID, which the filter
    /// then admits in place of reading each item's words; nil to read them.
    public var indexed: Set<UUID>?

    /// The days ahead "due soon" reaches.
    public static let dueSoonDays = 7

    public init(time: TimeEstimate? = nil, energy: Energy? = nil, dueSoon: Bool = false, context: UUID? = nil, words: String = "") {
        self.time = time
        self.energy = energy
        self.dueSoon = dueSoon
        self.context = context
        self.words = words
    }

    public var isEmpty: Bool { time == nil && energy == nil && !dueSoon && context == nil && ItemSearch.isEmpty(words) }

    /// The details a new action starts with, so the filter admits it: its time, energy and
    /// context.
    public func defaults(in bucket: Bucket, scheduled: LocalDate? = nil) -> CaptureDetails {
        .list(bucket, scheduled: scheduled, timeEstimate: time, energy: energy, contexts: context.map { [$0] } ?? [])
    }

    public func admits(_ item: Item, today: LocalDate) -> Bool {
        if let context {
            guard (item.contexts ?? []).contains(where: { $0.id == context }) else { return false }
        }
        if let time {
            guard let estimate = item.timeEstimate, estimate.rank <= time.rank else { return false }
        }
        if let energy {
            guard let needed = item.energy, needed.rank <= energy.rank else { return false }
        }
        if dueSoon {
            guard let due = item.dueDate.map(LocalDate.init(day:)), due <= today.adding(days: Self.dueSoonDays) else { return false }
        }
        if let indexed, !ItemSearch.isEmpty(words) { return indexed.contains(item.id) }
        return ItemSearch.has(item, words: words)
    }

    /// Whether it admits the item, or one of its subtasks at any level, out of the trash and not
    /// dropped.
    public func admitsWithin(_ item: Item, today: LocalDate) -> Bool {
        admits(item, today: today) || item.descendants.contains { !$0.isTrashed && $0.status != .dropped && admits($0, today: today) }
    }

    /// How a filtered Actions list shows a task's subtasks: only those it admits, or that have one
    /// it admits under them, with a task it doesn't admit itself dimmed.
    public func subtaskRows(nests: Bool, today: LocalDate, doneSince: Date, showsHidden: Bool) -> SubtaskRows {
        SubtaskRows(nests: nests, standsAlone: false, today: today, doneSince: doneSince, showsHidden: showsHidden).narrowed(by: self)
    }
}

extension TimeEstimate {
    fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension Energy {
    fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// A group of a list's items under one heading.
public struct ListGroup: Identifiable {
    public enum Heading {
        case context(Context)
        case project(Item)
        case area(Area)
        /// Who the items are for.
        case person(String)
        case noContext
        case noProject
        case noArea
        case noPerson
        /// The list isn't grouped.
        case all
    }

    public let heading: Heading
    public let items: [Item]

    public var id: String {
        switch heading {
        case .context(let context): "context-\(context.id)"
        case .project(let project): "project-\(project.id)"
        case .area(let area): "area-\(area.id)"
        case .person(let name): "person-\(name.lowercased())"
        case .noContext: "no-context"
        case .noProject: "no-project"
        case .noArea: "no-area"
        case .noPerson: "no-person"
        case .all: "all"
        }
    }
}

public enum ActionsList {
    /// Tasks' items: those in Actions or Waiting, open or done, but not dropped or in the Trash.
    public static let items = #Predicate<Item> {
        ($0.bucketRaw == "action" || $0.bucketRaw == "waiting") && $0.statusRaw != "dropped" && $0.trashedAt == nil
    }

    /// The tasks in Actions on `today` (items in it that aren't subtasks) that `filter` admits, in
    /// their order, in groups: by context in the contexts' order with a task in each of its
    /// contexts, by task (each task with subtasks heading its own group), by area, by who it's for
    /// in name order with a task under each person, or in one group. Hidden contexts don't count. Tasks without one come last, and empty groups are left
    /// out. With `withSubtasks`, a task is admitted when one of its subtasks is. Items in
    /// `keeping` stay as though still in Actions, such as a task rows were just put under.
    public static func groups(
        _ items: [Item], by grouping: ActionsGrouping, filter: ActionsFilter = ActionsFilter(), today: LocalDate, doneSince: Date?,
        showsHidden: Bool = false, withSubtasks: Bool = false, keeping: Set<UUID> = []
    ) -> [ListGroup] {
        let shown = items.filter {
            $0.parent == nil && ($0.isInActions(today: today, doneSince: doneSince, showsHidden: showsHidden) || keeping.contains($0.id))
                && (withSubtasks ? filter.admitsWithin($0, today: today) : filter.admits($0, today: today))
        }
        .sorted(by: Item.inListOrder)
        return grouped(shown, by: grouping)
    }

    /// `items`, in their order, grouped by `grouping`: under each of their contexts, the task
    /// they are, their area or each person they're for, those with none under a group of their
    /// own after the rest, or all in one group.
    public static func grouped(_ shown: [Item], by grouping: ActionsGrouping) -> [ListGroup] {
        switch grouping {
        case .context:
            return grouped(shown, none: .noContext) { item in
                (item.contexts ?? []).filter { !$0.isHidden }.map { Key($0.id.uuidString, ($0.sortOrder, $0.name), .context($0)) }
            }
        case .project:
            return grouped(shown, none: .noProject) { item in
                item.isProject ? [Key(item.id.uuidString, (item.sortOrder, item.title), .project(item))] : []
            }
        case .area:
            return grouped(shown, none: .noArea) { item in
                item.area.map { [Key($0.id.uuidString, ($0.sortOrder, $0.name), .area($0))] } ?? []
            }
        case .person:
            return grouped(shown, none: .noPerson) { item in
                Item.people(item.promisedTo).map { Key($0.lowercased(), (0, $0.lowercased()), .person($0)) }
            }
        case .none:
            return shown.isEmpty ? [] : [ListGroup(heading: .all, items: shown)]
        }
    }

    /// The days an action goes unchanged before the weekly review shows it.
    public static let unchangedDays = 14

    /// The items in Actions on `today` not changed in the last `unchangedDays` days, the one
    /// changed longest ago first, for the weekly review. Days start at `boundary`.
    public static func unchanged(
        _ items: [Item], today: LocalDate, boundary: DayBoundary, in calendar: Calendar, doneSince: Date?, showsHidden: Bool = false
    ) -> [Item] {
        let since = boundary.start(of: today.adding(days: 1 - unchangedDays), in: calendar)
        return items.filter { $0.modifiedAt < since && $0.isReadyAction(today: today, doneSince: doneSince, showsHidden: showsHidden) }
            .sorted { ($0.modifiedAt, $0.id.uuidString) < ($1.modifiedAt, $1.id.uuidString) }
    }

    /// How long an action has gone unchanged, `days` days: "2 weeks", or "3 months" from nine weeks
    /// on.
    public static func unchangedAge(days: Int) -> String {
        days < 63 ? "\(days / 7) weeks" : "\(days / 30) months"
    }

    /// Whole days since the item was last changed, by days that start at `boundary`.
    public static func daysUnchanged(_ item: Item, today: LocalDate, boundary: DayBoundary, in calendar: Calendar) -> Int {
        boundary.day(at: item.modifiedAt, in: calendar).days(to: today)
    }

    private struct Key {
        let id: String
        let order: (Double, String)
        let heading: ListGroup.Heading

        init(_ id: String, _ order: (Double, String), _ heading: ListGroup.Heading) {
            self.id = id
            self.order = order
            self.heading = heading
        }
    }

    private static func grouped(_ items: [Item], none: ListGroup.Heading, keys: (Item) -> [Key]) -> [ListGroup] {
        var found: [String: (key: Key, items: [Item])] = [:]
        var rest: [Item] = []
        for item in items {
            let itemKeys = keys(item)
            if itemKeys.isEmpty { rest.append(item) }
            for key in itemKeys { found[key.id, default: (key, [])].items.append(item) }
        }
        let groups = found.values
            .sorted { ($0.key.order.0, $0.key.order.1, $0.key.id) < ($1.key.order.0, $1.key.order.1, $1.key.id) }
            .map { ListGroup(heading: $0.key.heading, items: $0.items) }
        return rest.isEmpty ? groups : groups + [ListGroup(heading: none, items: rest)]
    }
}

extension ListGroup.Heading {
    /// What a list's heading calls the group; nil for the group of every item.
    public var title: String? {
        switch self {
        case .context(let context): context.name
        case .project(let project): project.displayTitle
        case .area(let area): area.displayName
        case .noContext: "Anywhere"
        case .noProject: "Not Under a Task"
        case .noArea: Area.noneName
        case .person(let name): name
        case .noPerson: "For No One"
        case .all: nil
        }
    }
}

extension ActionsFilter {
    /// The filters in use, in a few words, with `context`, the name of the context it's narrowed
    /// to: "“boiler” · Calls · up to 15 min · low energy".
    public func summary(context: String?) -> String {
        var parts: [String] = []
        let words = words.trimmingCharacters(in: .whitespaces)
        if !ItemSearch.isEmpty(words) { parts.append("“\(words)”") }
        if let context { parts.append(context) }
        if let time { parts.append("up to \(time.name)") }
        if let energy { parts.append(energy == .low ? "low energy" : "\(energy.name.lowercased()) energy or less") }
        if dueSoon { parts.append("due within a week") }
        return parts.joined(separator: " · ")
    }
}
