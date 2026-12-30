import Foundation
import TasksCore

/// The days the main window is on: one, or several in a row, picked in its calendar's month, which
/// Agenda and the Journal both show.
extension AppModel {
    /// The days picked, or today.
    var days: DayRun { pickedDays ?? DayRun(today) }

    /// The first day of the month the calendar shows.
    var month: LocalDate { pickedMonth ?? DayRun.month(of: today).first }

    /// Whether today is all that's picked, and its month is the one showing.
    var isOnToday: Bool { pickedDays == nil && month == DayRun.month(of: today).first }

    /// Whether Today has something to do: go to today, or in the Journal, show it in place of an
    /// item's journal or what its filter found.
    var canPickToday: Bool {
        !isOnToday || (page == .journal && (journalItem != nil || !ItemSearch.isEmpty(listWords[.journal] ?? "")))
    }

    /// The week `day` is in, by the first day of the week the Mac is set to.
    static func week(of day: LocalDate) -> DayRun { .week(of: day, weekStart: Calendar.current.firstWeekday) }

    /// Picks `days`. The calendar stays on its month while `shown`, or their first day, is among the
    /// weeks it draws, and otherwise goes to the month it's in. On Agenda nothing's selected or
    /// held in place any more, and the Journal shows the days in place of an item's journal or what its filter found.
    func pick(_ days: DayRun, showing shown: LocalDate? = nil) {
        let shown = shown ?? days.first
        if !MonthLayout.run(month, weekStart: Calendar.current.firstWeekday).contains(shown) { showMonth(of: shown) }
        let picked = days == DayRun(today) ? nil : days
        if page == .journal {
            if journalItem != nil { journalItem = nil }
            if listWords[.journal] != nil { listWords[.journal] = nil }
        }
        guard picked != pickedDays else { return }
        pickedDays = picked
        if page == .agenda, !isReviewing, isSearchEmpty {
            selection = []
            releaseHold()
        }
    }

    /// Picks today, and shows its month.
    func pickToday() {
        showMonth(of: today)
        pick(DayRun(today))
    }

    /// Shows the month `day` is in, leaving the days picked as they are.
    func showMonth(of day: LocalDate) {
        let first = DayRun.month(of: day).first
        let picked = first == DayRun.month(of: today).first ? nil : first
        if picked != pickedMonth { pickedMonth = picked }
    }

    /// Whether there are days to go `step` on to, -1 for back: always, except in the Journal on a
    /// single day, which goes to the nearest day with something in it.
    func canStepDays(by step: Int) -> Bool { stepped(by: step) != nil }

    /// Goes to the day after the one picked, or with -1 the day before; with several picked, as many
    /// that follow them; and in the Journal on a single day, the nearest with something in it.
    func stepDays(by step: Int) {
        if let days = stepped(by: step) { pick(days) }
    }

    private func stepped(by step: Int) -> DayRun? {
        guard page == .journal, days.isOneDay else { return days.stepped(by: step) }
        let around = journalDays(around: days.first)
        return (step < 0 ? around.before : around.after).map { DayRun($0) }
    }
}
