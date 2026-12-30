import Foundation
import SwiftData

/// Where a move puts items: a list, as the sidebar and Move To name it, Agenda's Today, another day
/// in the calendar, or a column of the Overview.
public enum MovePlace: Hashable, Sendable {
    case list(Bucket)
    case today
    case day(LocalDate)
    case column(OverviewColumn)
}

/// One change a move makes to an item, in the order `MoveSteps.steps` gives them.
public enum MoveStep: Hashable, Sendable {
    /// Marked not done, taking back the next copy of a repeat.
    case reopen
    /// Moved to a list by the lists' own rules (`Clarifier.move`): filed from the Inbox and
    /// Reference, activated from Someday, taken back from Waiting, put back in the Inbox.
    case move(Bucket)
    /// Moved to Waiting, keeping who it's waiting for, or given someone when it has no one.
    case waitFor
    /// Its scheduled day and time taken off.
    case unschedule
    /// Scheduled for a day, filed in Actions from the Inbox.
    case schedule(LocalDate)
    case markDone
    case trash
}

/// The one rule for every move: a move puts an item in the place it names, making whatever
/// changes that takes, and can be made only when it can put it there.
public enum MoveSteps {
    /// The steps that put `item` in `place` on `today`, in order: none when it's there already,
    /// and nil when it can't go there. `doneSince` is when what's done today began, for the
    /// Overview's columns.
    public static func steps(for item: Item, to place: MovePlace, today: LocalDate, doneSince: Date?) -> [MoveStep]? {
        if item.isTrashed { return place == .list(.trash) ? [] : nil }
        guard item.status != .dropped else { return nil }
        switch place {
        case .list(let bucket): return toList(item, bucket)
        case .today: return toDay(item, today)
        case .day(let day): return toDay(item, day)
        case .column(let column): return toColumn(item, column, today: today, doneSince: doneSince)
        }
    }

    private static func toList(_ item: Item, _ bucket: Bucket) -> [MoveStep]? {
        guard item.list != bucket else { return [] }
        switch bucket {
        case .inbox: return [.move(.inbox)]
        case .trash: return [.trash]
        case .waiting: return item.canWait ? [.waitFor] : nil
        case .action: return [.move(.action)]
        case .someday, .reference: return [.move(bucket)]
        }
    }

    /// On Agenda's `day` as something to do: open, in Actions, scheduled for it.
    private static func toDay(_ item: Item, _ day: LocalDate) -> [MoveStep]? {
        if item.status == .open, item.list == .action, item.day(.scheduled) == day { return [] }
        var steps: [MoveStep] = item.status == .done ? [.reopen] : []
        if [.waiting, .someday, .reference].contains(item.list) { steps.append(.move(.action)) }
        return steps + [.schedule(day)]
    }

    private static func toColumn(_ item: Item, _ column: OverviewColumn, today: LocalDate, doneSince: Date?) -> [MoveStep]? {
        if Overview.column(of: item, today: today, doneSince: doneSince, showsHidden: true) == column { return [] }
        let reopening: [MoveStep] = item.status == .done ? [.reopen] : []
        switch column {
        case .inbox:
            return reopening + (item.list == .inbox ? [] : [.move(.inbox)])
        case .doneToday:
            return item.takesDone && item.status == .open && Overview.isDoneToday(item, today: today) ? [.markDone] : nil
        case .today:
            return toDay(item, today)
        case .waiting:
            return item.canWait ? reopening + [.waitFor] : nil
        case .actions:
            guard !(item.day(.due).map { $0 <= today } ?? false) else { return nil }
            let moving: [MoveStep] = item.list == .action ? [] : [.move(.action)]
            let unscheduling: [MoveStep] = (item.day(.scheduled).map { $0 <= today } ?? false) ? [.unschedule] : []
            return reopening + moving + unscheduling
        }
    }

    /// Makes `steps` to `item`, without saving: the undos of what each changed, and whether a
    /// step opened it again, which isn't among them, as marking it done again undoes it. `person`
    /// is who it waits for when it waits for no one yet.
    @MainActor
    public static func make(
        _ steps: [MoveStep], to item: Item, today: LocalDate, waitingFor person: String? = nil, calendar: Calendar = .current,
        at now: Date = .now
    ) -> (undos: [Clarifier.Undo], reopened: Bool) {
        guard let context = item.modelContext else { preconditionFailure("The item isn't in a context") }
        var undos: [Clarifier.Undo] = []
        var reopened = false
        for step in steps {
            switch step {
            case .reopen:
                item.reopen(at: now)
                RepeatCopies.takeBack(after: item, in: context, at: now)
                reopened = true
            case .move(let bucket):
                undos += Clarifier.move([item], to: bucket, today: today)
            case .waitFor:
                let name = item.waitingFor == nil ? person ?? "" : ""
                undos.append(Clarifier.file(item, ClarifyOutcome(.waiting(person: name, followUp: item.day(.followUp))), today: today))
            case .unschedule:
                undos.append(Clarifier.Undo([item] + [item.repeatRule].compactMap { $0 }, title: item.title))
                item.setDay(nil, for: .scheduled, at: now)
                item.scheduledTime = nil
            case .schedule(let day):
                undos.append(Clarifier.Undo([item] + [item.repeatRule].compactMap { $0 }, title: item.title))
                item.start(on: day, in: calendar, at: now)
            case .markDone:
                if let undo = Clarifier.toggleDone([item], today: today, in: context, at: now).undo { undos.append(undo) }
            case .trash:
                undos.append(Clarifier.file(item, ClarifyOutcome(.trash), today: today))
            }
        }
        return (undos, reopened)
    }
}
