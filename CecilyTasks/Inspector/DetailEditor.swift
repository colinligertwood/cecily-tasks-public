import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The editor of a detail of `items` that's typed or picked in a calendar, as the inspector and a
/// row's tag open it in a popover: a day, or how they repeat. Details chosen from a list are a
/// menu (`DetailChoices`), and the event's are too.
struct DetailEditor: View {
    let items: [Item]
    let field: ItemField
    @Environment(AppModel.self) private var model

    var body: some View {
        switch field {
        case .due, .scheduled, .followUp, .hideUntil:
            let shared = Shared(items) { $0.day(field) }
            DayEditor(day: shared.flatMap { if case .same(let day) = $0 { day } else { nil } } ?? nil) { day in
                model.edit(items, named: field.undoName) { $0.setDay(day, for: field) }
            }
        case .repeats:
            RepeatEditor(items: items, today: model.today)
        default:
            EmptyView()
        }
    }

    /// Whether `field` is edited here, rather than chosen from a menu.
    static func edits(_ field: ItemField) -> Bool {
        [.due, .scheduled, .followUp, .hideUntil, .repeats].contains(field)
    }
}
