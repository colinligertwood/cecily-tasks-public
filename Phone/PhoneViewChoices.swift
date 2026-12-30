import Foundation
import Observation
import SwiftData
import SwiftUI
import TasksCore

/// How the lists are shown, the same in each, remembered on the device: whether Agenda shows all
/// of each stop's events, and whether the lists keep what's done today, and Agenda's Today the
/// events that have ended. A task's arrow shows or folds its own subtasks in the one place it's
/// tapped, a part of a list, while the app runs.
@MainActor
@Observable
final class PhoneViewChoices {
    /// The tasks opened by their arrows, each with the place it was opened in.
    private(set) var openedTasks: Set<OpenedTask> = []

    struct OpenedTask: Hashable {
        let place: String
        let id: UUID
    }

    /// Whether `item` has its subtasks nested under it in `place`.
    func showsSubtasks(of item: Item, at place: String) -> Bool {
        openedTasks.contains(OpenedTask(place: place, id: item.id))
    }

    /// Folds `item`'s subtasks away in `place` when they're showing under it there, and shows them
    /// when they're not.
    func toggleSubtasks(of item: Item, at place: String) {
        openedTasks.formSymmetricDifference([OpenedTask(place: place, id: item.id)])
    }

    var showsAllEvents = UserDefaults.standard.bool(forKey: "phone-shows-all-events") {
        didSet { UserDefaults.standard.set(showsAllEvents, forKey: "phone-shows-all-events") }
    }
    var showsDone = !UserDefaults.standard.bool(forKey: "phone-hides-done") {
        didSet { UserDefaults.standard.set(!showsDone, forKey: "phone-hides-done") }
    }

    /// When an item done since then is still in its list, struck through: the start of `day`
    /// while Show Done is on, or else never.
    func doneSince(in day: TasksDay) -> Date {
        showsDone ? day.start : .distantFuture
    }

    /// How a list shows its subtasks in `place`: under the tasks whose arrows opened them there.
    func subtaskRows(standsAlone: Bool, in day: TasksDay, place: String) -> SubtaskRows {
        var rows = SubtaskRows(nests: false, standsAlone: standsAlone, today: day.today, doneSince: doneSince(in: day))
        let opened = openedTasks
        rows.opensTask = { opened.contains(OpenedTask(place: place, id: $0.id)) }
        return rows
    }

    func rows(_ items: [Item], standsAlone: Bool, in day: TasksDay, place: String) -> [ListRow] {
        ListRow.rows(items, subtasks: subtaskRows(standsAlone: standsAlone, in: day, place: place))
    }
}

extension View {
    /// A list's title menu, with Show Done, ticked while it's on.
    func phoneViewMenu() -> some View {
        modifier(PhoneViewMenu())
    }
}

private struct PhoneViewMenu: ViewModifier {
    @Environment(PhoneViewChoices.self) private var choices

    func body(content: Content) -> some View {
        content.toolbarTitleMenu {
            Toggle("Show Done", systemImage: "checkmark.circle", isOn: Bindable(choices).showsDone)
        }
    }
}
