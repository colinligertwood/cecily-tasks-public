import Foundation

/// The Overview's columns of items, left to right.
public enum OverviewColumn: String, CaseIterable, Sendable {
    case inbox
    case actions
    case today
    case waiting
    case doneToday
}

/// Which of the Overview's columns each item is in: the furthest along of those it's in, Done
/// Today, then Waiting, then Today, then Actions, with the Inbox keeping its own open items.
public enum Overview {
    /// The column `item` is in on `today`, or nil when it isn't on the board. Today has what
    /// Agenda's Today lists as due or scheduled, from whichever list; Done Today, what was done
    /// since `doneSince` in the Inbox, Actions, Waiting or Today.
    public static func column(of item: Item, today: LocalDate, doneSince: Date?, showsHidden: Bool = false) -> OverviewColumn? {
        guard !item.isTrashed, item.isListed(today: today, doneSince: doneSince, showsHidden: showsHidden) else { return nil }
        let inToday = isDue(item, today: today) || (item.list == .action && isScheduled(item, today: today))
        if item.isDone { return isDoneToday(item, today: today) ? .doneToday : nil }
        switch item.list {
        case .inbox: return .inbox
        case .waiting: return .waiting
        default: break
        }
        if inToday { return .today }
        return item.list == .action ? .actions : nil
    }

    /// Whether an item in the Actions column is in its Scheduled Later part, at the column's foot:
    /// scheduled for a day after `today`.
    public static func isScheduledLater(_ item: Item, today: LocalDate) -> Bool {
        item.isScheduledLater(today: today)
    }

    /// Whether `item`, done, is in Done Today: it's in the Inbox, Actions or Waiting, or in Today.
    static func isDoneToday(_ item: Item, today: LocalDate) -> Bool {
        [.inbox, .action, .waiting].contains(item.list) || isDue(item, today: today)
            || (item.list == .action && isScheduled(item, today: today))
    }

    private static func isDue(_ item: Item, today: LocalDate) -> Bool {
        item.day(.due).map { $0 <= today } ?? false
    }

    private static func isScheduled(_ item: Item, today: LocalDate) -> Bool {
        item.day(.scheduled).map { $0 <= today } ?? false
    }
}
