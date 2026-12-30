import Foundation
import SwiftData

/// Keeps what's under a note in Reference a note: a note has sub-notes, never subtasks.
///
/// An open item under a note is filed in Reference with it, and one done or dropped comes out
/// from under it, keeping its list. A note moved out of Reference takes its sub-notes with it, and
/// a sub-note moved out by itself comes out from under its note. A note can still be under a task
/// in another list, as what's kept for it. A meeting has nothing under it: what's under one comes
/// out from under it, keeping its list.
public enum NoteTree {
    /// Applies the rules to `items` and everything under them, without saving. Each item changed
    /// gets `now` as when it was modified; with no `now`, `modifiedAt` is left as it is, so every
    /// device works out the same values. The items changed.
    @discardableResult
    public static func settle(_ items: [Item], at now: Date? = .now) -> [Item] {
        var changed: [Item] = []
        var seen: Set<UUID> = []
        for item in items { settle(item, at: now, changed: &changed, seen: &seen) }
        return changed
    }

    /// Settles `item` once it's been put in another list, from Reference when `wasNote`: moved
    /// out of Reference, its sub-notes go with it, into its new list, and from under a note it
    /// comes out from under it; moved in, what's under it becomes notes.
    public static func moved(_ item: Item, wasNote: Bool, at now: Date = .now) {
        if wasNote, item.bucket != .reference {
            for subNote in item.descendants where subNote.bucket == .reference {
                subNote.bucket = item.bucket
                subNote.modifiedAt = now
            }
        }
        if item.bucket != .reference, item.parent?.bucket == .reference {
            item.parent = nil
            item.modifiedAt = now
        }
        settle([item], at: now)
    }

    /// Applies the rules to every item in `context`, without saving or changing `modifiedAt`.
    public static func settleAll(in context: ModelContext) throws {
        let items = try context.fetch(FetchDescriptor<Item>())
        settle(items.filter { $0.parent == nil }, at: nil)
    }

    private static func settle(_ item: Item, at now: Date?, changed: inout [Item], seen: inout Set<UUID>) {
        guard seen.insert(item.id).inserted else { return }
        if let parent = item.parent, parent.isMeeting {
            item.parent = nil
            item.sortOrder = parent.sortOrder
            if let now { item.modifiedAt = now }
            changed.append(item)
        } else if let parent = item.parent, parent.bucket == .reference, item.bucket != .reference {
            if item.status == .open {
                item.bucket = .reference
            } else {
                item.parent = nil
            }
            if let now { item.modifiedAt = now }
            changed.append(item)
        }
        for child in item.children ?? [] { settle(child, at: now, changed: &changed, seen: &seen) }
    }
}

extension Item {
    /// Whether it's a note under another: in Reference while its note is, and out from under it
    /// when it's moved anywhere else.
    public var isSubNote: Bool { bucket == .reference && parent?.bucket == .reference }
}
