import Foundation

extension Item {
    /// Whether it can be waiting for someone: anything not in the Trash.
    public var canWait: Bool { !isTrashed }

    /// Takes off its scheduled day and time and its due date.
    func takeOffDates() {
        scheduledDate = nil
        scheduledTime = nil
        dueDate = nil
    }
}

extension Clarifier {
    /// Moves `items` to `bucket`, by the lists' rules: into Actions, activating those on Someday and
    /// taking back those waiting for someone; into Someday, an open task with its subtasks; into
    /// Reference; back into the Inbox, keeping their details, to be filed again. Those in `bucket`
    /// already, and moves to Waiting or the Trash, are left to their own decisions. The undos of
    /// what was done.
    @MainActor
    public static func move(_ items: [Item], to bucket: Bucket, today: LocalDate) -> [Undo] {
        let moving = items.filter { $0.list != bucket }
        switch bucket {
        case .action:
            let fromSomeday = moving.filter { $0.list == .someday }
            let fromWaiting = moving.filter { $0.list == .waiting }
            let rest = moving.filter { $0.list != .someday && $0.list != .waiting }
            return [fromSomeday.isEmpty ? nil : activate(fromSomeday), fromWaiting.isEmpty ? nil : takeBack(fromWaiting)].compactMap(\.self)
                + rest.map { file($0, ClarifyOutcome(.action), today: today) }
        case .someday:
            let tasks = moving.filter { $0.isProject && $0.status == .open }
            let rest = moving.filter { !($0.isProject && $0.status == .open) }
            return tasks.compactMap { moveToSomeday($0) } + rest.map { file($0, ClarifyOutcome(.someday), today: today) }
        case .reference:
            return moving.map { file($0, ClarifyOutcome(.reference), today: today) }
        case .inbox:
            return moving.map { moveToInbox($0) }
        case .waiting, .trash:
            return []
        }
    }

    /// Puts `item` back in the Inbox with its details as they are.
    @MainActor
    private static func moveToInbox(_ item: Item, at now: Date = .now) -> Undo {
        let undo = Undo([item], title: item.title)
        let wasNote = item.bucket == .reference
        item.bucket = .inbox
        item.modifiedAt = now
        NoteTree.moved(item, wasNote: wasNote, at: now)
        return undo
    }
}
