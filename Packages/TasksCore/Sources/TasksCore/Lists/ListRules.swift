import Foundation

// What puts an item in a list on a given day. `today` is the day from
// `DayBoundary`, and `doneSince` the moment it started: items done since then stay in their
// lists, struck through, until the next day starts. How a list shows subtasks is `ListRow.rows`.

extension Item {
    /// Hidden until a day after `today`, or under a task that is.
    public func isHidden(today: LocalDate) -> Bool {
        if day(.hideUntil).map({ $0 > today }) ?? false { return true }
        return parent?.isHidden(today: today) ?? false
    }

    /// Whether it can be marked done: anything but a note in Reference, which is kept rather than
    /// done.
    public var takesDone: Bool { kind != .note }

    /// Done, as it shows: a note never is, whatever its status.
    public var isDone: Bool { takesDone && status == .done }

    /// Open, or done since `doneSince`; a note counts as open even when it's done. Nil for open
    /// only.
    public func isCurrent(doneSince: Date?) -> Bool {
        switch status {
        case .open: true
        case .done: !takesDone || (doneSince.map { (completedAt ?? .distantPast) >= $0 } ?? false)
        case .dropped: false
        }
    }

    /// Whether `field`'s day has gone by with the item still open: a due date missed, or a day it
    /// was to be done on, its scheduled day, passed without its being done. Other fields are never
    /// overdue.
    public func isOverdue(_ field: ItemField, today: LocalDate) -> Bool {
        guard status == .open, field == .due || field == .scheduled, let day = day(field) else { return false }
        return day < today
    }

    /// Scheduled for a day after `today`.
    public func isScheduledLater(today: LocalDate) -> Bool {
        scheduledDate.map { LocalDate(day: $0) > today } ?? false
    }

    /// Open and out of the trash, with subtasks: an item other items can be put under.
    public var takesSubtasks: Bool { status == .open && !isTrashed && isProject }

    /// Whether the item is in the area, directly or through its project. Every item is in a nil area.
    public func isIn(area: UUID?) -> Bool {
        guard let area else { return true }
        return (self.area ?? project?.area)?.id == area
    }

    /// Under a task that takes its subtasks out of every list: one on Someday or in the trash,
    /// dropped, or done before `doneSince` (any that's done, when it's nil).
    public func isInGoneProject(doneSince: Date? = nil) -> Bool {
        ancestors.contains {
            $0.bucket == .someday || $0.isTrashed || $0.status == .dropped || ($0.status == .done && !$0.isCurrent(doneSince: doneSince))
        }
    }

    /// Whether the item is shown in a list on `today`: open or done since `doneSince`, not hidden
    /// unless `showsHidden`, and not under a task that's gone.
    public func isListed(today: LocalDate, doneSince: Date?, showsHidden: Bool = false) -> Bool {
        isCurrent(doneSince: doneSince) && (showsHidden || !isHidden(today: today)) && !isInGoneProject(doneSince: doneSince)
    }

    /// Whether one of its subtasks is a next step on `today`: open, out of the trash, and in
    /// Actions (Waiting included) or starting on a later day.
    public func hasNextStep(today: LocalDate) -> Bool {
        (children ?? []).contains { $0.status == .open && !$0.isTrashed && ($0.bucket == .action || $0.isScheduledLater(today: today)) }
    }

    /// Whether the item is in Actions on `today`: an action out of the trash, whoever it's waiting
    /// for and whatever day it starts, open or done since `doneSince`, and listed.
    public func isInActions(today: LocalDate, doneSince: Date? = nil, showsHidden: Bool = false) -> Bool {
        !isTrashed && bucket == .action && isListed(today: today, doneSince: doneSince, showsHidden: showsHidden)
    }

    /// Whether the item is an action that can be done on `today`: in Actions, not waiting for
    /// anyone, and not starting on a later day.
    public func isReadyAction(today: LocalDate, doneSince: Date? = nil, showsHidden: Bool = false) -> Bool {
        list == .action && isInActions(today: today, doneSince: doneSince, showsHidden: showsHidden) && !isScheduledLater(today: today)
    }

    /// Stalled: an open task in Actions' place with subtasks, none of which is a next
    /// step. It's in Actions itself, with no next action.
    public func isStalled(today: LocalDate) -> Bool {
        status == .open && list == .action && isProject && !hasNextStep(today: today)
    }

    /// Its open subtasks in Actions' place, in their order.
    public var openSubtasks: [Item] {
        (children ?? [])
            .filter { $0.status == .open && $0.list == .action }
            .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
}
