import Foundation
import SwiftData

extension Item {
    /// Open and out of the Trash in Reference, linked to a calendar event: a meeting things can be
    /// raised at.
    public var isMeeting: Bool { calendarEventID != nil && bucket == .reference && status == .open && !isTrashed }

    /// The meetings it's still to be raised at, by title, leaving out any that's closed or in
    /// the Trash.
    public var meetingsToRaiseAt: [Item] { Raisings.meetings(stillToRaise: raisings ?? []) }

    /// Whether it, or a task it's under, comes after the first open subtask of a task that's One
    /// at a Time.
    public var waitsItsTurn: Bool {
        var current = self
        while let parent = current.parent {
            if parent.isSequential, current.status == .open {
                let next = (parent.children ?? []).filter { $0.status == .open && !$0.isTrashed }
                    .min { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
                if next?.id != current.id { return true }
            }
            current = parent
        }
        return false
    }
}

/// A row of a meeting's To Raise list: its item, whether it's been raised there, which keeps it
/// there for the rest of the day, and whether it's dimmed, as a step that waits its turn.
public struct ToRaiseRow: Identifiable {
    public let raising: Raising
    public let item: Item
    public let isRaised: Bool
    public let isDimmed: Bool

    public var id: UUID { item.id }
}

/// What a meeting's To Raise list shows.
public enum ToRaise {
    /// `raisings`, one meeting's, as rows in their order: those still to be raised, and those
    /// raised since `doneSince`, of items open or done since then, and the items of `held`
    /// whenever they were raised or done. An item in the Trash, dropped, on Someday, or under a
    /// task that's gone isn't shown, and one hidden until a later day only with `showsHidden`.
    public static func rows(
        _ raisings: [Raising], today: LocalDate, doneSince: Date, showsHidden: Bool = false, keeping held: Set<UUID> = []
    ) -> [ToRaiseRow] {
        raisings.sorted(by: inOrder).compactMap { raising in
            guard let item = raising.item else { return nil }
            let since = held.contains(item.id) ? Date.distantPast : doneSince
            guard shows(item, today: today, doneSince: since, showsHidden: showsHidden), raising.raisedAt.map({ $0 >= since }) ?? true
            else { return nil }
            return ToRaiseRow(raising: raising, item: item, isRaised: raising.raisedAt != nil, isDimmed: item.waitsItsTurn)
        }
    }

    /// How many open items are still to be raised at `meeting`, leaving out what's hidden today.
    public static func stillToRaise(at meeting: Item, today: LocalDate) -> Int {
        (meeting.raisingsHere ?? []).count { raising in
            guard raising.raisedAt == nil, let item = raising.item else { return false }
            return item.status == .open && shows(item, today: today, doneSince: .distantFuture, showsHidden: false)
        }
    }

    private static func shows(_ item: Item, today: LocalDate, doneSince: Date, showsHidden: Bool) -> Bool {
        !item.isTrashed && item.bucket != .someday && item.isListed(today: today, doneSince: doneSince, showsHidden: showsHidden)
    }

    static func inOrder(_ a: Raising, _ b: Raising) -> Bool {
        (a.sortOrder, a.createdAt) < (b.sortOrder, b.createdAt)
    }
}

/// One meeting an item can be raised at, as a choice for some items: on while every one is still
/// to be raised there.
public struct RaiseAtChoice: Identifiable {
    public let meeting: Item
    public let isOn: Bool

    public var id: UUID { meeting.id }
}

/// Changes to what's raised where. Each returns how to undo it, or nil when nothing changed, and
/// leaves saving to the caller.
public enum Raisings {
    /// The meetings in the store, by title.
    public static func meetings(in context: ModelContext) -> [Item] {
        let items = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.calendarEventID != nil }))) ?? []
        return items.filter(\.isMeeting).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The meetings of `raisings` not yet raised at, by title, leaving out any that's closed or in
    /// the Trash.
    public static func meetings(stillToRaise raisings: [Raising]) -> [Item] {
        raisings.filter { $0.raisedAt == nil }.compactMap(\.meeting)
            .filter { $0.status == .open && !$0.isTrashed }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The meetings `items` can be raised at, with those any of them is still to be raised at,
    /// and without any of `items` themselves.
    public static func choices(for items: [Item], in context: ModelContext) -> [RaiseAtChoice] {
        var meetings = meetings(in: context)
        for meeting in items.flatMap(\.meetingsToRaiseAt) where !meetings.contains(where: { $0.id == meeting.id }) { meetings.append(meeting) }
        return meetings.filter { meeting in !items.contains { $0.id == meeting.id } }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { meeting in RaiseAtChoice(meeting: meeting, isOn: !items.isEmpty && items.allSatisfy { isStillToRaise($0, at: meeting) }) }
    }

    /// Takes `meeting` off `items` when every one is still to be raised there, or otherwise raises
    /// them all there.
    public static func toggle(_ meeting: Item, for items: [Item], in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        items.allSatisfy { isStillToRaise($0, at: meeting) }
            ? takeOff(items, from: meeting, in: context) : add(items, at: meeting, in: context, at: now)
    }

    /// Raises `items` at `meeting`, after what's there; one raised there already is to be raised
    /// again. A meeting's own note isn't raised at itself.
    public static func add(_ items: [Item], at meeting: Item, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        let raising = items.filter { canAdd($0, at: meeting) }
        guard let first = raising.first else { return nil }
        let existing = raising.compactMap { find($0, at: meeting, in: context) }
        var made: [RecordID] = []
        let before = Clarifier.Undo([first as any SyncModel] + existing, title: first.title)
        for item in raising { if let new = put(item, at: meeting, in: context, at: now) { made.append(new.recordID) } }
        return Clarifier.Undo(before: before.before, made: made, title: before.title)
    }

    /// Raises `item` at `meetings`, for an item being made, which an undo deletes along with them.
    static func raise(_ item: Item, at meetings: [Item], in context: ModelContext, at now: Date = .now) {
        for meeting in meetings where meeting.id != item.id { _ = put(item, at: meeting, in: context, at: now) }
    }

    /// Takes `meeting` off `items`, deleting each one's record there.
    public static func takeOff(_ items: [Item], from meeting: Item, in context: ModelContext) -> Clarifier.Undo? {
        let found = items.compactMap { item in find(item, at: meeting, in: context).map { (item, $0) } }
        guard let first = found.first else { return nil }
        let undo = Clarifier.Undo(
            before: [(first.0.recordID, first.0.syncFields())], removed: found.map { ($0.1.recordID, $0.1.syncFields()) }, title: first.0.title)
        for (_, raising) in found { context.delete(raising) }
        return undo
    }

    /// Whether `item` is in `meeting`'s list, raised there or not.
    public static func isInList(_ item: Item, at meeting: Item) -> Bool {
        (item.raisings ?? []).contains { $0.meeting?.id == meeting.id }
    }

    /// Whether `item` has been raised at `meeting`, which is still on its list until the day ends.
    public static func isRaised(_ item: Item, at meeting: Item) -> Bool {
        (item.raisings ?? []).contains { $0.meeting?.id == meeting.id && $0.raisedAt != nil }
    }

    /// Ticks `item` as raised at `meeting`, and nowhere else, or unticks it when it's ticked.
    public static func toggleRaised(_ item: Item, at meeting: Item, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        toggleRaised([item], at: meeting, in: context, at: now)
    }

    /// Unticks `items` at `meeting` when every one is ticked there, or otherwise ticks those that
    /// aren't. Items not in its list are left alone.
    public static func toggleRaised(_ items: [Item], at meeting: Item, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        let raisings = items.compactMap { find($0, at: meeting, in: context) }
        guard let first = items.first, !raisings.isEmpty else { return nil }
        let undo = Clarifier.Undo(raisings, title: items.count == 1 ? first.title : "\(items.count) items")
        let raising = raisings.contains { $0.raisedAt == nil }
        for each in raisings where (each.raisedAt == nil) == raising {
            each.raisedAt = raising ? now : nil
            each.modifiedAt = now
        }
        return undo
    }

    /// Puts `moving` in `meeting`'s list before `next`, or at the end with nil, in their order,
    /// raising there any that aren't.
    public static func place(_ moving: [Item], before next: Item?, at meeting: Item, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo?
    {
        let items = moving.filter { $0.id != meeting.id }
        guard let first = items.first else { return nil }
        let existing = (meeting.raisingsHere ?? []).sorted(by: ToRaise.inOrder)
        let before = Clarifier.Undo([first as any SyncModel] + existing, title: first.title)
        var made: [RecordID] = []
        for item in items where !isStillToRaise(item, at: meeting) {
            if let new = put(item, at: meeting, in: context, at: now) { made.append(new.recordID) }
        }
        let placed = items.compactMap { find($0, at: meeting, in: context) }
        var order = existing.filter { raising in !placed.contains { $0.id == raising.id } }
        let position = next.flatMap { next in order.firstIndex { $0.item?.id == next.id } } ?? order.count
        order.insert(contentsOf: placed, at: position)
        for (index, raising) in order.enumerated() where raising.sortOrder != Double(index) {
            raising.sortOrder = Double(index)
            raising.modifiedAt = now
        }
        return Clarifier.Undo(before: before.before, made: made, title: before.title)
    }

    /// Whether `add(_:at:in:at:)` would raise any of `items` at `meeting`.
    public static func canAdd(_ items: [Item], at meeting: Item) -> Bool {
        items.contains { canAdd($0, at: meeting) }
    }

    private static func canAdd(_ item: Item, at meeting: Item) -> Bool {
        item.id != meeting.id && !isStillToRaise(item, at: meeting)
    }

    private static func isStillToRaise(_ item: Item, at meeting: Item) -> Bool {
        (item.raisings ?? []).contains { $0.meeting?.id == meeting.id && $0.raisedAt == nil }
    }

    private static func find(_ item: Item, at meeting: Item, in context: ModelContext) -> Raising? {
        let id = Raising.id(item: item.id, meeting: meeting.id)
        return try? context.fetch(FetchDescriptor<Raising>(predicate: #Predicate { $0.id == id })).first
    }

    /// Makes `item`'s record at `meeting` and returns it, or returns nil having made one there
    /// already to be raised again.
    private static func put(_ item: Item, at meeting: Item, in context: ModelContext, at now: Date) -> Raising? {
        if let existing = find(item, at: meeting, in: context) {
            existing.raisedAt = nil
            existing.modifiedAt = now
            return nil
        }
        let raising = Raising()
        raising.id = Raising.id(item: item.id, meeting: meeting.id)
        raising.createdAt = now
        raising.modifiedAt = now
        raising.sortOrder = ((meeting.raisingsHere ?? []).map(\.sortOrder).max()).map { $0 + 1 } ?? 0
        context.insert(raising)
        raising.item = item
        raising.meeting = meeting
        return raising
    }
}
