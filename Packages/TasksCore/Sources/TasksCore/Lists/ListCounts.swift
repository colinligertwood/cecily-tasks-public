import Foundation

/// How many items each list has on `today`, for the sidebar. Agenda's is what's on Today: what
/// starts, is due or is to be followed up on today or earlier. The Inbox's and Waiting's are their
/// open items, subtasks included, as those lists show a subtask by itself. Actions', Someday's and
/// Reference's are their open items that aren't subtasks, as those lists show a subtask only
/// under its task, with Reference's leaving out meetings, which Meetings' counts; Actions' include those waiting for someone, which it shows too. The Trash's is everything in it. `overdue`, for the app's icon, is how
/// many of what's on Today, leaving out what's to be followed up on, are past their due date.
public struct ListCounts: Equatable, Sendable {
    public var today = 0
    public var overdue = 0
    public var waiting = 0
    public var inbox = 0
    public var actions = 0
    public var someday = 0
    public var reference = 0
    public var meetings = 0
    public var trash = 0

    public init() {}

    public init(_ items: [Item], today: LocalDate) {
        let onToday = Timeline.placements(items, today: today, doneSince: nil).filter { $0.day == today }
        self.today = onToday.count
        overdue = onToday.count { $0.part != .followUp && $0.item.isOverdue(.due, today: today) }
        for item in items {
            if item.isTrashed {
                trash += 1
                continue
            }
            guard item.isListed(today: today, doneSince: nil) else { continue }
            if item.bucket == .action, item.parent == nil { actions += 1 }
            switch item.list {
            case .inbox: inbox += 1
            case .waiting: waiting += 1
            case .someday where item.parent == nil: someday += 1
            case .reference where item.isMeeting: meetings += 1
            case .reference where item.parent == nil: reference += 1
            default: break
            }
        }
    }
}
