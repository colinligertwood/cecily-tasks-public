import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// An item in one of the states the board and moves tell apart, made on `OverviewTests.today`.
enum BoardItem: String, CaseIterable, Sendable {
    case inbox, inboxDueToday, inboxDoneToday
    case action, actionScheduledToday, actionScheduledEarlier, actionScheduledLater, actionDueToday, actionDueEarlier
    case actionDoneToday, actionDoneYesterday, actionHidden
    case waiting, waitingDueToday, waitingDoneToday
    case someday, somedayDueToday
    case note, noteWithSubNotes
    case trashed, dropped

    @MainActor
    func make(in context: ModelContext) -> Item {
        let today = OverviewTests.today
        let doneToday = OverviewTests.doneSince.addingTimeInterval(3600)
        let list: Bucket =
            switch self {
            case .inbox, .inboxDueToday, .inboxDoneToday: .inbox
            case .someday, .somedayDueToday: .someday
            case .note, .noteWithSubNotes: .reference
            default: .action
            }
        let item = context.insertItem(rawValue, list)
        switch self {
        case .inboxDueToday, .actionDueToday, .waitingDueToday, .somedayDueToday: item.dueDate = today.storedDate
        case .actionDueEarlier: item.dueDate = today.adding(days: -2).storedDate
        case .actionScheduledToday: item.scheduledDate = today.storedDate
        case .actionScheduledEarlier: item.scheduledDate = today.adding(days: -3).storedDate
        case .actionScheduledLater: item.scheduledDate = today.adding(days: 4).storedDate
        case .actionHidden: item.hideUntil = today.adding(days: 2).storedDate
        case .inboxDoneToday, .actionDoneToday, .waitingDoneToday:
            item.status = .done
            item.completedAt = doneToday
        case .actionDoneYesterday:
            item.status = .done
            item.completedAt = OverviewTests.doneSince.addingTimeInterval(-3600)
        case .noteWithSubNotes: context.insertItem("A page of the note", .reference, under: item)
        case .trashed: item.trashedAt = doneToday
        case .dropped: item.status = .dropped
        default: break
        }
        if [.waiting, .waitingDueToday, .waitingDoneToday].contains(self) { item.waitingOn = "Priya" }
        return item
    }
}

@MainActor
struct OverviewTests {
    nonisolated static let today = LocalDate(2026, 11, 10)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    static let doneSince = today.date(in: calendar, hour: 4)

    @Test(arguments: [
        (BoardItem.inbox, OverviewColumn.inbox), (.inboxDueToday, .inbox), (.inboxDoneToday, .doneToday),
        (.action, .actions), (.actionScheduledToday, .today), (.actionScheduledEarlier, .today), (.actionScheduledLater, .actions),
        (.actionDueToday, .today), (.actionDueEarlier, .today), (.actionDoneToday, .doneToday),
        (.waiting, .waiting), (.waitingDueToday, .waiting), (.waitingDoneToday, .doneToday),
        (.somedayDueToday, .today),
    ])
    func anItemIsInTheColumnFurthestAlong(_ state: BoardItem, _ column: OverviewColumn) throws {
        let item = state.make(in: try .inMemory(seeded: true))
        #expect(Overview.column(of: item, today: Self.today, doneSince: Self.doneSince) == column)
    }

    @Test(arguments: [BoardItem.actionDoneYesterday, .actionHidden, .someday, .note, .noteWithSubNotes, .trashed, .dropped])
    func anItemOffTheBoardIsInNoColumn(_ state: BoardItem) throws {
        let item = state.make(in: try .inMemory(seeded: true))
        #expect(Overview.column(of: item, today: Self.today, doneSince: Self.doneSince) == nil)
    }

    @Test func aHiddenActionIsInActionsWhileHiddenItemsShow() throws {
        let item = BoardItem.actionHidden.make(in: try .inMemory(seeded: true))
        #expect(Overview.column(of: item, today: Self.today, doneSince: Self.doneSince, showsHidden: true) == .actions)
    }

    @Test func doneItemsAreOffTheBoardWhileWhatsDoneIsHidden() throws {
        let item = BoardItem.actionDoneToday.make(in: try .inMemory(seeded: true))
        #expect(Overview.column(of: item, today: Self.today, doneSince: .distantFuture) == nil)
    }

    @Test func onlyAnActionScheduledForALaterDayIsScheduledLater() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let later = BoardItem.actionScheduledLater.make(in: context)
        let ready = BoardItem.action.make(in: context)
        #expect(Overview.isScheduledLater(later, today: Self.today) && !Overview.isScheduledLater(ready, today: Self.today))
    }
}
