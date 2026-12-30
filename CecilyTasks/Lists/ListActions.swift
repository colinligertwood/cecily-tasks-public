import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

extension ItemTableActions {
    /// What an item table does with the rows of `items` and `events`, shown in `order`, selected
    /// in `selection`, in a list or in an open item: the context menu for the selected rows (or
    /// the one clicked), an event's its own; Return, a double-click or Space opening one row in its
    /// window; Delete moving the selected items to the Trash; ⌘C copying them as Markdown; and
    /// Escape clearing the selection. The menu has `listCommands` for the items, or Done and Move
    /// to Trash when it gives nil, and Move To when the list `movesTo`. `arrow` takes the arrow
    /// keys the table doesn't.
    @MainActor static func forRows(
        _ items: [Item], events: [CalendarEvent] = [], order: [UUID], selection: Binding<Set<UUID>>, model: AppModel,
        listCommands: (([Item]) -> [RowMenuItem])? = nil, movesTo: Bool = true,
        arrow: @escaping (KeyEquivalent, EventModifiers) -> Bool = { _, _ in false }
    ) -> ItemTableActions {
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let chosen = { (ids: Set<UUID>) in
            items.filter { ids.contains($0.id) }.sorted { place[$0.id, default: .max] < place[$1.id, default: .max] }
        }
        let event = { (ids: Set<UUID>) in ids.count == 1 ? events.first { $0.selectionID == ids.first } : nil }
        let open = { (ids: Set<UUID>) -> Bool in
            if let event = event(ids) {
                model.openInWindow(.event(event))
                return true
            }
            guard ids.count == 1, let id = ids.first, items.contains(where: { $0.id == id }) else { return false }
            model.openInWindow(.item(id))
            return true
        }
        return ItemTableActions(
            menu: { ids in
                if let event = event(ids) { return RowMenuItem.event(event, model: model) }
                let rows = chosen(ids)
                return RowMenuItem.forItems(
                    rows, model: model, select: { selection.wrappedValue = $0 },
                    hideUntil: { item in
                        selection.wrappedValue = [item.id]
                        model.edit(.field(.hideUntil))
                    }, listCommands: listCommands?(rows), movesTo: movesTo)
            },
            open: { ids in _ = open(ids) },
            space: { open(selection.wrappedValue) },
            delete: {
                guard !selection.wrappedValue.isEmpty, let action = KeyCommand.trash.action else { return }
                let rows = model.commandItems
                if model.can(action, rows) { model.perform(action, rows) }
            },
            copy: {
                let rows = chosen(selection.wrappedValue)
                if !rows.isEmpty { model.copyMarkdown(rows) }
            },
            clear: { selection.wrappedValue = [] },
            arrow: arrow)
    }
}

extension AppModel {
    /// Goes to the day before or after, as Go ▸ Previous Day and Next Day do, with ← or → while the
    /// main window shows Agenda and no item or event is open. False for any other key.
    func stepDays(_ key: KeyEquivalent, modifiers: EventModifiers) -> Bool {
        guard openItem == nil, openEvent == nil else { return false }
        guard modifiers.isDisjoint(with: [.command, .option, .control, .shift]), key == .leftArrow || key == .rightArrow else { return false }
        guard page == .agenda, !isReviewing, isSearchEmpty else { return false }
        stepDays(by: key == .leftArrow ? -1 : 1)
        return true
    }
}

extension RowMenuItem {
    /// The context menu for the rows of `chosen`, in the order they're shown: an item's window's
    /// inspector, Open for one, `listCommands` (Done and Move to Trash when they're nil), Copy, Move
    /// To when the list `movesTo`, their details, a task's own commands, Skip This One, Schedule for
    /// Today, and Hide Until…. `select` chooses rows for the inspector and for editing their
    /// details, and `hideUntil` opens Hide Until for an item.
    @MainActor static func forItems(
        _ chosen: [Item], model: AppModel, select: @escaping (Set<UUID>) -> Void,
        hideUntil: @escaping (Item) -> Void, listCommands: [RowMenuItem]?, movesTo: Bool
    ) -> [RowMenuItem] {
        let ids = Set(chosen.map(\.id))
        var entries: [RowMenuItem] = []
        if !chosen.isEmpty, model.activeWindow.root != nil {
            entries.append(
                .button(model.showsInspector ? "Hide Inspector" : "Show Inspector", key: KeyCommand.inspector) {
                    if !model.showsInspector { select(ids) }
                    model.showsInspector.toggle()
                })
        }
        if ids.count == 1, let id = ids.first {
            entries += [
                .button("Open", key: KeyCommand.openInWindow) { model.openInWindow(.item(id)) },
                .separator,
            ]
        }
        entries += listCommands ?? RowMenuItem.doneAndTrash(chosen, model: model)
        if !chosen.isEmpty {
            entries += [.separator, .button("Copy", shortcut: KeyboardShortcut("c")) { model.copyMarkdown(chosen) }]
        }
        if movesTo, chosen.contains(where: { !$0.isTrashed }) {
            entries += [.separator, RowMenuItem.moveTo(chosen, model: model)]
        }
        if chosen.contains(where: { !$0.isTrashed }) {
            if !movesTo { entries.append(.separator) }
            entries.append(RowMenuItem.details(of: chosen, model: model, select: select))
        }
        if chosen.count == 1, let task = chosen.first, !task.isTrashed {
            entries += [
                .separator,
                .button(task.newSubItemTitle, key: KeyCommand.newSubtask) { model.newSubtask(of: task) },
                .button(ItemAction.addAttachment.name(for: [task])) { model.attachingTo = task },
            ]
            if !MarkdownExport.openSubtasks(of: task).isEmpty {
                entries.append(.button(ItemAction.copyOpenSubtasks.name(for: [task])) { model.copyOpenSubtasks(of: task) })
            }
            entries.append(.button("Export as Markdown…") { model.exportMarkdown(task) })
            if task.isProject, task.takesDone, task.status == .open {
                entries.append(.button(ItemAction.drop.name(for: [task])) { model.drop(task) })
            }
        }
        let repeating = chosen.filter { $0.status == .open && $0.repeatRule != nil }
        if !repeating.isEmpty, repeating.count == chosen.count {
            entries += [.separator, .button(ItemAction.skip.name(for: repeating)) { model.skip(repeating) }]
        }
        let startable = chosen.filter { model.can(.today, [$0]) }
        if !startable.isEmpty || (chosen.count == 1 && chosen.allSatisfy { !$0.isTrashed }) { entries.append(.separator) }
        if !startable.isEmpty {
            entries.append(.button(ItemAction.today.name(for: startable), key: KeyCommand.today) { model.startToday(startable) })
        }
        if chosen.count == 1, let item = chosen.first, !item.isTrashed {
            entries.append(
                .button("Hide Until…", key: KeyCommand.hideUntil) { hideUntil(item) })
            if item.isHidden(today: model.today), item.hideUntil != nil {
                entries.append(.button(ItemAction.showNow.name(for: [item])) { model.hide(item, until: nil) })
            }
        }
        return entries
    }
}
