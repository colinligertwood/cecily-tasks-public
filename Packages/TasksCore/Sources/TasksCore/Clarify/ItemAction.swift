import Foundation

/// What the Item menu, a row's menu and their keys do to the items they act on.
public enum ItemAction: Hashable, Sendable {
    case done
    case today
    case move(Bucket)
    case trash
    case putBack
    case showNow
    case skip
    case activate
    case nudge
    case takeBack
    case drop
    case copyOpenSubtasks
    case addAttachment
    case arrange(Arrangement)
}

extension ItemAction {
    /// Whether every one of `items` that can be done is done, so Done marks them not done.
    public static func allDone(_ items: [Item]) -> Bool {
        let doable = items.filter(\.takesDone)
        return !doable.isEmpty && doable.allSatisfy { $0.status == .done }
    }

    /// Done's name for items that are all done, or not: Mark as Not Done, or Mark as Done.
    public static func doneName(isDone: Bool) -> String {
        isDone ? "Mark as Not Done" : "Mark as Done"
    }

    /// Whether it does something to `items` on `today`, with what's done since `doneSince` still
    /// showing: the same as when a list's menu offers it, and for moving, whenever an item can go
    /// there from where it is. Moving rows in their list (`arrange`) depends on the rows shown, and
    /// isn't decided here: it's always false.
    public func applies(to items: [Item], today: LocalDate, doneSince: Date?) -> Bool {
        guard !items.isEmpty else { return false }
        let live = items.allSatisfy { !$0.isTrashed }
        let single = items.count == 1 ? items.first : nil
        switch self {
        case .done:
            return live && items.contains(where: \.takesDone)
        case .today:
            return items.contains { MoveSteps.steps(for: $0, to: .today, today: today, doneSince: doneSince)?.isEmpty == false }
        case .move(let bucket):
            return live && items.contains { $0.list != bucket } && bucket != .trash
        case .trash:
            return live
        case .putBack:
            return items.contains { $0.isTrashed }
        case .showNow:
            guard let single else { return false }
            return single.hideUntil != nil && single.isHidden(today: today)
        case .skip:
            return items.allSatisfy { $0.status == .open && $0.repeatRule != nil }
        case .activate:
            return items.contains { $0.list == .someday }
        case .nudge, .takeBack:
            return items.contains { $0.list == .waiting }
        case .drop:
            guard let single else { return false }
            return single.isProject && single.takesDone && single.status == .open && !single.isTrashed
        case .copyOpenSubtasks:
            guard let single else { return false }
            return !MarkdownExport.openSubtasks(of: single).isEmpty
        case .addAttachment:
            return single != nil && live
        case .arrange:
            return false
        }
    }

    /// Its name in a menu, for `items`.
    public func name(for items: [Item]) -> String {
        switch self {
        case .done: Self.doneName(isDone: Self.allDone(items))
        case .today: "Schedule for Today"
        case .move(let bucket): "Move to \(bucket.moveToTitle(for: items))"
        case .trash: "Move to Trash"
        case .putBack: "Put Back"
        case .showNow: "Show Now"
        case .skip: "Skip This One"
        case .activate: "Activate"
        case .nudge: "Nudge"
        case .takeBack: "Take Back"
        case .drop: "Drop Task"
        case .copyOpenSubtasks: "Copy Open Subtasks"
        case .addAttachment: "Add Attachment…"
        case .arrange(.up): "Move Up"
        case .arrange(.down): "Move Down"
        case .arrange(.intoAbove): "Move Into Task Above"
        case .arrange(.outOfTask): "Move Out of Task"
        }
    }
}

extension Bucket {
    /// The list's name in Move To for `items`: Waiting with an ellipsis when it will ask who one
    /// of them is waiting for.
    public func moveToTitle(for items: [Item]) -> String {
        self == .waiting && items.contains { $0.waitingFor == nil } ? "Waiting…" : title
    }
}

extension Raisings {
    /// The name of marking items raised at a meeting: Mark as Not Raised once they all are, or
    /// Mark as Raised.
    public static func markName(isRaised: Bool) -> String {
        isRaised ? "Mark as Not Raised" : "Mark as Raised"
    }
}
