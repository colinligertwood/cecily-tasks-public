import Foundation
import SwiftData

/// A new item while its title is being typed: where it will go, and the title so far. Nothing is
/// in the store until it's made, and an empty one makes nothing.
public struct NewItemDraft: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// At the top of a list: in `bucket`, on the `scheduled` day if there is one, and in the
        /// area with the `area` ID.
        case list(bucket: Bucket, scheduled: LocalDate?, area: UUID?)
        /// At the end of the subtasks of the task with this ID, with a copy of its details.
        case subtask(of: UUID)
        /// At the top of Actions, in the area of the meeting with this ID, as a task from it.
        case task(fromMeeting: UUID)
    }

    public var place: Place
    public var title: String

    public init(_ place: Place, title: String = "") {
        self.place = place
        self.title = title
    }

    /// A draft for a new subtask of `parent`, or nil when it can't have one: in the Trash, or
    /// as deep as subtasks go.
    public static func subtask(of parent: Item) -> NewItemDraft? {
        guard parent.takesSubItems else { return nil }
        return NewItemDraft(.subtask(of: parent.id))
    }

    /// A draft for a new task from `meeting`, or nil when it isn't a meeting.
    public static func task(from meeting: Item) -> NewItemDraft? {
        guard meeting.isMeeting else { return nil }
        return NewItemDraft(.task(fromMeeting: meeting.id))
    }

    /// A draft for what's made in `item`'s open page: a new task from it when it's a meeting, and
    /// otherwise a new subtask of it.
    public static func subItem(of item: Item) -> NewItemDraft? {
        item.isMeeting ? task(from: item) : subtask(of: item)
    }

    /// The title as it's kept: on one line, without spaces at either end.
    public var trimmedTitle: String {
        title.replacing("\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { trimmedTitle.isEmpty }

    /// Makes the item with its title, and the undo that takes it away again. Nil for an empty
    /// title, for a subtask whose task is gone or can't have one, or for a task from a meeting
    /// that's gone or is no longer a meeting.
    @MainActor
    public func make(in context: ModelContext) -> (item: Item, undo: Clarifier.Undo)? {
        guard !isEmpty else { return nil }
        let made: Item
        switch place {
        case .list(let bucket, let scheduled, let area):
            made = NewRecord.item(in: bucket, scheduled: scheduled, area: area, in: context)
        case .subtask(let id):
            guard let parent = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first,
                let subtask = NewRecord.subtask(of: parent, in: context)
            else { return nil }
            made = subtask
        case .task(let id):
            guard let meeting = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first, meeting.isMeeting
            else { return nil }
            made = NewRecord.item(in: .action, area: meeting.area?.id, in: context)
            made.fromMeeting = meeting
        }
        made.title = trimmedTitle
        return (made, Clarifier.Undo([made], made: [made.recordID], title: made.title))
    }
}
