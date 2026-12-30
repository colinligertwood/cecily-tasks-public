import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Files an item, as a decision that can be undone.
    func file(_ item: Item, _ outcome: ClarifyOutcome) {
        file([item], outcome)
    }

    /// Files each item the same way, as one decision that can be undone, once those lacking a
    /// detail required where it files them have it (`requiring`).
    func file(_ items: [Item], _ outcome: ClarifyOutcome) {
        guard !items.isEmpty else { return }
        requiring(items, into: outcome.destination.list, named: outcome.destination.undoName) { [weak self] _ in
            self?.fileNow(items, outcome)
        }
    }

    private func fileNow(_ items: [Item], _ outcome: ClarifyOutcome) {
        takingOut(items)
        let undos = items.map { Clarifier.file($0, outcome, today: today) }
        save()
        register(undos, named: outcome.destination.undoName)
    }

    /// Schedules the items for today, with whatever else puts each on Today as something to do
    /// (`MoveSteps`), as one decision that can be undone: an Inbox item is filed in Tasks, one
    /// waiting for someone taken back, one in Someday activated, one in Notes moved to Tasks,
    /// and a done one opened again. Those it can't schedule, or that are scheduled for today
    /// already, are left as they are. Rows that stay in Tasks hold their places while selected;
    /// the rest leave their lists. Those lacking a detail required in Tasks are asked for it first
    /// (`requiring`).
    func startToday(_ items: [Item]) {
        requiring(items, into: .action, named: "Schedule for Today") { [weak self] _ in self?.startTodayNow(items) }
    }

    private func startTodayNow(_ items: [Item]) {
        let staying = items.filter {
            $0.list == .action && MoveSteps.steps(for: $0, to: .today, today: today, doneSince: doneSince) == [.schedule(today)]
        }
        let moved = move(items, to: .today, named: "Schedule for Today")
        hold(staying)
        takingOut(moved.filter { item in !staying.contains { $0 === item } })
    }

    /// Whether dragged rows can be dropped on `day` in the calendar: it changes something for one of
    /// them.
    func canStart(_ drags: [ItemsDrag], on day: LocalDate) -> Bool { !starting(drags, on: day).isEmpty }

    /// Schedules dragged rows for `day`, with whatever else puts each there as something to do
    /// (`MoveSteps`), as Agenda in the sidebar does for today: one decision that can be undone,
    /// "Schedule for Today", or "Change Scheduled Date" for another day. Those lacking a detail required
    /// in Tasks are asked for it first (`requiring`). False when there are none it can schedule.
    @discardableResult
    func start(_ drags: [ItemsDrag], on day: LocalDate) -> Bool {
        let starting = starting(drags, on: day)
        guard !starting.isEmpty else { return false }
        let name = day == today ? "Schedule for Today" : "Change Scheduled Date"
        requiring(starting, into: .action, named: name) { [weak self] _ in self?.move(starting, to: .day(day), named: name) }
        selection = []
        return true
    }

    /// Those of the dragged rows that scheduling for `day` changes.
    private func starting(_ drags: [ItemsDrag], on day: LocalDate) -> [Item] {
        items(drags).filter { MoveSteps.steps(for: $0, to: .day(day), today: today, doneSince: doneSince)?.isEmpty == false }
    }

    /// Marks the items done, or open again when they all are. Each stays where it is, struck
    /// through while done, until the next day starts, or while Show Done is off, until the
    /// selection changes. A repeating item makes its next copy when
    /// it's done, and opening it again takes the copy back.
    func toggleDone(_ items: [Item]) {
        let items = items.filter(\.takesDone)
        guard !items.isEmpty else { return }
        takenOut = Set(items.map(\.id))
        let (reopened, undo) = Clarifier.toggleDone(items, today: today, in: context)
        guard reopened || undo != nil else { return }
        if !showsDoneHere, !reopened { hold = Hold(rows: Set(items.map(\.id)).union(hold?.rows ?? [])) }
        save()
        if let undo {
            register([undo], named: "Mark as Done")
        } else {
            register(named: "Mark as Not Done") { [weak self] in self?.toggleDone(items) }
        }
    }
}
