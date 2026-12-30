import Foundation

/// The lists and pages of the Mac's main window, in its sidebar's order: the Overview; Agenda and Waiting, planned work;
/// the Inbox, Tasks and Someday, what's still to plan; Notes, Meetings and the Journal, for
/// reference; and the Trash.
public enum Page: String, CaseIterable, Identifiable, Hashable, Sendable {
    case overview = "Overview"
    case agenda = "Agenda"
    case waiting = "Waiting"
    case inbox = "Inbox"
    case actions = "Tasks"
    case someday = "Someday"
    case reference = "Notes"
    case meetings = "Meetings"
    case journal = "Journal"
    case trash = "Trash"

    public var id: Self { self }

    /// Whether the filters narrow the page: the Inbox, Tasks and Someday, the lists still to plan.
    public var isFiltered: Bool { [.inbox, .actions, .someday].contains(self) }

    /// The pages in the sidebar, in its order: every one but the Overview, which is Agenda shown as
    /// a board.
    public static var inSidebar: [Page] {
        allCases.filter { $0 != .overview }
    }

    /// Its symbol, in the sidebar and wherever the list is named.
    public var symbol: String {
        switch self {
        case .overview: "rectangle.split.3x1"
        case .agenda: "calendar"
        case .inbox: "tray"
        case .actions: "checklist"
        case .waiting: "hourglass"
        case .someday: "moon.zzz"
        case .reference: "books.vertical"
        case .meetings: "person.2"
        case .journal: "book.closed"
        case .trash: "trash"
        }
    }

    /// The list it is in the weekly review, if it's one of them.
    public var reviewList: ReviewList? {
        switch self {
        case .agenda: .agenda
        case .inbox: .inbox
        case .actions: .actions
        case .waiting: .waiting
        case .someday: .someday
        case .overview, .reference, .meetings, .journal, .trash: nil
        }
    }

    /// The page of a list in the weekly review.
    public init(_ list: ReviewList) {
        switch list {
        case .agenda: self = .agenda
        case .inbox: self = .inbox
        case .actions: self = .actions
        case .waiting: self = .waiting
        case .someday: self = .someday
        }
    }
}

extension Page {
    /// What dropping rows on the page in the sidebar does: Schedule for Today on Agenda, moving to
    /// the list, or Move to Trash; nothing on the Overview, Meetings or the Journal, which aren't
    /// lists an item is moved to.
    public var dropAction: ItemAction? {
        switch self {
        case .overview, .meetings, .journal: nil
        case .agenda: .today
        case .waiting: .move(.waiting)
        case .actions: .move(.action)
        case .someday: .move(.someday)
        case .reference: .move(.reference)
        case .trash: .trash
        case .inbox: .move(.inbox)
        }
    }

    /// Where an item added on the page goes: its bucket, and its scheduled day on Agenda, `today`.
    /// An item added to Waiting goes in Tasks, to be given who it's waiting for; one added on the
    /// Overview, Meetings, the Journal or the Trash goes in the Inbox.
    public func newItemPlace(today: LocalDate) -> (bucket: Bucket, scheduled: LocalDate?) {
        switch self {
        case .overview, .inbox: (.inbox, nil)
        case .actions: (.action, nil)
        case .agenda: (.action, today)
        case .waiting: (.waiting, nil)
        case .someday: (.someday, nil)
        case .reference: (.reference, nil)
        case .meetings, .journal, .trash: (.inbox, nil)
        }
    }
}
