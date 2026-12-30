import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The choices for a detail of `items` chosen from a list, as the inspector and a row's tag show
/// them in a menu and `DetailSheet` in a dialog: the task they're under, their contexts, area, time, energy, and who they're
/// waiting for or for, each ticked while every item has it; nil for a detail that isn't chosen
/// from a list. `name` asks for a new area, context or person to be named, for every item.
@MainActor
enum DetailChoices {
    static func choices(for field: ItemField, of items: [Item], model: AppModel, name: @escaping (ItemField) -> Void) -> Choices? {
        if field == .raiseAt { return raiseAt(items, model: model) }
        if field == .meeting, items.count == 1, let item = items.first { return meeting(of: item, model: model) }
        guard let options = DetailOptions.options(for: field, of: items, in: model.context) else { return nil }
        let choices = options.map { option in
            Choices.Choice(option.name, isOn: option.isOn) { model.edit(items, named: field.undoName, option.change) }
        }
        let new = field.newTitle.isEmpty ? nil : Choices.Choice(field.newTitle, isOn: false) { name(field) }
        return Choices(choices, new: new, takesSeveral: field == .contexts || field == .promisedTo)
    }

    /// The lists `items` can be moved to, the one they're all in ticked, as Move To has them. Their
    /// rows stay where they are until the selection changes.
    static func list(of items: [Item], model: AppModel) -> Choices {
        Choices(
            Bucket.choosable.compactMap { bucket in
                let isOn = items.allSatisfy { $0.list == bucket }
                guard isOn || model.can(.move(bucket), items) else { return nil }
                return Choices.Choice(bucket.moveToTitle(for: items), isOn: isOn) {
                    if !isOn { model.changeList(of: items, to: bucket) }
                }
            })
    }

    /// The repeating events `item` can be linked to, ticked while it is, then Unlink while it's
    /// linked; while the calendars can't be read, a way to allow it.
    static func meeting(of item: Item, model: AppModel) -> Choices {
        let unlink = item.calendarEventID.map { id in [Choices.Choice("Unlink", isOn: false) { model.linkMeeting(nil, to: id) }] } ?? []
        let feed = CalendarFeed.shared
        guard feed.isShowing else {
            return Choices([], actions: [Choices.Choice("Allow Access to Calendars…", isOn: false) { SettingsWindow.open(.calendars) }] + unlink)
        }
        let series = feed.series.map { event in
            let isOn = AgendaEvents.isLinked(item, to: event.seriesID)
            return Choices.Choice(event.displayTitle, isOn: isOn) { model.linkMeeting(isOn ? nil : item, to: event.seriesID) }
        }
        return Choices(series.isEmpty ? [Choices.Choice("No Repeating Events", isOn: false) {}] : series, actions: unlink)
    }

    /// The notes `event`'s series can be linked to, of `notes`, the linked one ticked, then Open it,
    /// New Item (a note named like the event and linked to it), and Unlink.
    static func note(for event: CalendarEvent, among notes: [Item], model: AppModel) -> Choices {
        let linked = AgendaEvents.linkedNote(for: event, in: notes)
        let choices = AgendaEvents.meetingNotes(in: notes).map { note in
            let isOn = note.id == linked?.id
            return Choices.Choice(note.displayTitle, isOn: isOn) { model.linkMeeting(isOn ? nil : note, to: event.seriesID) }
        }
        var actions: [Choices.Choice] = []
        if let linked { actions.append(Choices.Choice("Open \(linked.displayTitle)", isOn: false) { model.open(Opened.item(linked.id)) }) }
        actions.append(Choices.Choice("New Item", isOn: false) { model.newEventItem(for: event) })
        if let linked {
            actions.append(Choices.Choice("Unlink", isOn: false) { model.linkMeeting(nil, to: linked.calendarEventID ?? event.seriesID) })
        }
        return Choices(choices, actions: actions)
    }

    /// The meetings `items` can be raised at, or a line saying there are none.
    private static func raiseAt(_ items: [Item], model: AppModel) -> Choices {
        let choices = Raisings.choices(for: items, in: model.context)
        guard !choices.isEmpty else { return Choices.noMeetings }
        return Choices(
            choices.map { choice in
                Choices.Choice(choice.meeting.displayTitle, isOn: choice.isOn) { model.toggleRaiseAt(choice.meeting, for: items) }
            }, takesSeveral: true)
    }
}
