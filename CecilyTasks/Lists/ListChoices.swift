import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// A choice in a menu that narrows the lists, as the menu bar, the toolbar and the filter bar show it: its
/// name, its symbol and key where it has them, whether it's chosen, and what choosing it does. A
/// choice that `startsGroup` has a line before it.
struct ListChoice {
    let name: String
    var symbol: String?
    var key: KeyboardShortcut?
    var startsGroup = false
    var isChosen: () -> Bool = { false }
    let choose: () -> Void
}

/// The choices in the menus that narrow the lists: the area, and the filters' time, energy and
/// context.
@MainActor
enum ListChoices {
    /// How `page`'s list can be grouped: the Inbox by the day each came in, then each way Tasks
    /// can be; Tasks and Someday each way Tasks can be; the Trash by the day each was trashed or
    /// the list it came from.
    static func groupings(of page: Page, _ model: AppModel) -> [ListChoice] {
        if page == .trash {
            return TrashGrouping.allCases.map { grouping in
                ListChoice(name: grouping.name, isChosen: { model.trashGrouping == grouping }, choose: { model.trashGrouping = grouping })
            }
        }
        let each = ActionsGrouping.allCases.map { grouping in
            ListChoice(
                name: grouping.name, startsGroup: page == .inbox && grouping == ActionsGrouping.allCases.first,
                isChosen: { model.grouping(of: page) == grouping }, choose: { model.setGrouping(grouping, of: page) })
        }
        guard page == .inbox else { return each }
        return [ListChoice(name: "By Day Added", isChosen: { model.inboxGrouping == nil }, choose: { model.inboxGrouping = nil })] + each
    }

    /// All Areas, then each area in Settings' order, then Edit Areas….
    static func areas(_ model: AppModel) -> [ListChoice] {
        let areas = (try? model.context.fetch(FetchDescriptor<Area>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let all = ListChoice(name: "All Areas", isChosen: { model.area == nil }, choose: { model.area = nil })
        let each = areas.enumerated().map { index, area in
            let id = area.id
            return ListChoice(
                name: area.displayName, startsGroup: index == 0,
                isChosen: { model.area == id }, choose: { model.area = id })
        }
        let edit = ListChoice(name: "Edit Areas…", startsGroup: true, choose: { SettingsWindow.open(.areas) })
        return [all] + each + [edit]
    }

    /// Any Time, then each estimate.
    static func times(_ model: AppModel) -> [ListChoice] {
        [ListChoice(name: "Any Time", isChosen: { model.actionsFilter.time == nil }, choose: { model.actionsFilter.time = nil })]
            + TimeEstimate.allCases.enumerated().map { index, time in
                ListChoice(
                    name: time.longName, startsGroup: index == 0, isChosen: { model.actionsFilter.time == time },
                    choose: { model.actionsFilter.time = time })
            }
    }

    /// Any Energy, then each level.
    static func energies(_ model: AppModel) -> [ListChoice] {
        [ListChoice(name: "Any Energy", isChosen: { model.actionsFilter.energy == nil }, choose: { model.actionsFilter.energy = nil })]
            + Energy.allCases.enumerated().map { index, energy in
                ListChoice(
                    name: energy.name, startsGroup: index == 0, isChosen: { model.actionsFilter.energy == energy },
                    choose: { model.actionsFilter.energy = energy })
            }
    }

    /// Any Due Date, then Due Within a Week.
    static func dueDates(_ model: AppModel) -> [ListChoice] {
        [
            ListChoice(name: "Any Due Date", isChosen: { !model.actionsFilter.dueSoon }, choose: { model.actionsFilter.dueSoon = false }),
            ListChoice(
                name: "Due Within a Week", startsGroup: true, isChosen: { model.actionsFilter.dueSoon },
                choose: { model.actionsFilter.dueSoon = true }),
        ]
    }

    /// Any Context, then each context the filter can be narrowed to, with its symbol.
    static func contexts(_ model: AppModel) -> [ListChoice] {
        [ListChoice(name: "Any Context", isChosen: { model.actionsFilter.context == nil }, choose: { model.actionsFilter.context = nil })]
            + model.filterContexts.enumerated().map { index, context in
                let id = context.id
                return ListChoice(
                    name: context.name, symbol: context.symbol.isEmpty ? ItemField.contexts.symbol : context.symbol, startsGroup: index == 0,
                    isChosen: { model.actionsFilter.context == id }, choose: { model.actionsFilter.context = id })
            }
    }

    /// The name of a limit on the Overview's Today column: No Limit, or how many items.
    static func todayLimitName(_ limit: Int) -> String {
        limit == 0 ? "No Limit" : "\(limit) Items"
    }
}
