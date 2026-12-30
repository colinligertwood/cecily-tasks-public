import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// One entry of a row's context menu on the Mac, built into AppKit menu items by
/// `RowMenuItem.fill(_:with:)`.
enum RowMenuItem {
    /// A command, with the key shown beside it, greyed out when it's disabled.
    case button(String, key: KeyCommand? = nil, shortcut: KeyboardShortcut? = nil, isEnabled: Bool = true, action: () -> Void)
    /// A command ticked while `isOn`.
    case toggle(String, isOn: Bool, action: () -> Void)
    case submenu(String, [RowMenuItem])
    case separator
}

extension RowMenuItem {
    /// Replaces `menu`'s items with `entries`, leaving out a separator at either end or next to
    /// another.
    @MainActor static func fill(_ menu: NSMenu, with entries: [RowMenuItem]) {
        menu.removeAllItems()
        for entry in entries {
            if case .separator = entry {
                if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
            } else {
                menu.addItem(entry.menuItem())
            }
        }
        if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
    }

    @MainActor private func menuItem() -> NSMenuItem {
        switch self {
        case .button(let title, let key, let shortcut, let isEnabled, let action):
            let item = NSMenuItem.closure(title, action: action)
            item.isEnabled = isEnabled
            if let key { item.showKey(key) }
            if let shortcut { item.show(shortcut) }
            return item
        case .toggle(let title, let isOn, let action):
            let item = NSMenuItem.closure(title, action: action)
            item.state = isOn ? .on : .off
            return item
        case .submenu(let title, let entries):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            Self.fill(submenu, with: entries)
            item.submenu = submenu
            return item
        case .separator:
            return .separator()
        }
    }
}

/// What a menu item does when it's chosen: its target, kept by the item.
final class MenuAction: NSObject {
    private let perform: () -> Void

    init(_ perform: @escaping () -> Void) {
        self.perform = perform
    }

    @objc func choose() {
        perform()
    }
}

extension NSMenuItem {
    /// An item titled `title` that does `action` when it's chosen.
    static func closure(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let target = MenuAction(action)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.choose), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        return item
    }

    /// Shows `command`'s key beside the title, as the menu bar does.
    func showKey(_ command: KeyCommand) {
        if command.bare == KeyCommand.deleteKey {
            keyEquivalent = "\u{8}"
            keyEquivalentModifierMask = []
            return
        }
        guard let chord = command.chord else { return }
        show(chord)
    }

    /// Shows `chord` beside the title.
    func show(_ chord: KeyboardShortcut) {
        keyEquivalent = String(chord.key.character).lowercased()
        var flags: NSEvent.ModifierFlags = []
        if chord.modifiers.contains(.command) { flags.insert(.command) }
        if chord.modifiers.contains(.option) { flags.insert(.option) }
        if chord.modifiers.contains(.control) { flags.insert(.control) }
        if chord.modifiers.contains(.shift) { flags.insert(.shift) }
        keyEquivalentModifierMask = flags
    }
}

extension RowMenuItem {
    /// Done, or Mark as Not Done when they're all done, unless they're all notes, which aren't
    /// done, then Move to Trash.
    @MainActor static func doneAndTrash(_ items: [Item], model: AppModel) -> [RowMenuItem] {
        let done: [RowMenuItem] =
            items.contains(where: \.takesDone)
            ? [.button(ItemAction.done.name(for: items), key: KeyCommand.done) { model.toggleDone(items) }, .separator]
            : []
        return done + [moveToTrash(items, model: model)]
    }

    /// Move to Trash, for the items.
    @MainActor static func moveToTrash(_ items: [Item], model: AppModel) -> RowMenuItem {
        .button(ItemAction.trash.name(for: items), key: KeyCommand.trash) { model.file(items, ClarifyOutcome(.trash)) }
    }

    /// Mark as Raised at `meeting`, or Mark as Not Raised once they've all been raised there, for
    /// items none of which is done.
    @MainActor static func raised(_ items: [Item], at meeting: Item, model: AppModel) -> [RowMenuItem] {
        guard !items.isEmpty, !items.contains(where: \.isDone) else { return [] }
        let title = Raisings.markName(isRaised: items.allSatisfy { Raisings.isRaised($0, at: meeting) })
        return [.button(title) { model.toggleRaised(items, at: meeting) }]
    }

    /// The lists the items can be moved to, as the Item menu has them, greyed out where they
    /// can't go.
    @MainActor static func moveTo(_ items: [Item], model: AppModel) -> RowMenuItem {
        let commands = [KeyCommand.toWaiting, .toInbox, .toActions, .toSomeday, .toReference]
        return .submenu(
            "Move To",
            commands.compactMap { command in
                guard let action = command.action, case .move(let bucket) = action else { return nil }
                return .button(bucket.moveToTitle(for: items), key: command, isEnabled: model.can(action, items)) {
                    model.perform(action, items)
                }
            })
    }

    /// The items' details, each opening its editor for all of them, once `select` has selected
    /// them, and greyed out where they don't all have it.
    @MainActor static func details(of items: [Item], model: AppModel, select: @escaping (Set<UUID>) -> Void) -> RowMenuItem {
        let ids = Set(items.map(\.id))
        let groups = KeyCommand.details.map { group in
            group.compactMap { command in
                command.detail.map { request in
                    RowMenuItem.button(command.menuTitle, key: command, isEnabled: model.canEdit(request, of: items)) {
                        select(ids)
                        model.edit(request)
                    }
                }
            }
        }
        return .submenu("Details", Array(groups.joined(separator: [.separator])))
    }

    /// A selected event's menu: Open, in its window, Join while it has a meeting to join,
    /// and the item its series is linked to.
    @MainActor static func event(_ event: CalendarEvent, model: AppModel) -> [RowMenuItem] {
        var entries: [RowMenuItem] = [
            .button("Open", key: KeyCommand.openInWindow) { model.openInWindow(.event(event)) }
        ]
        if let meeting = CalendarFeed.shared.meetingToJoin(event) {
            entries.append(.button("Join") { LinkApps.open(meeting.url) })
        }
        guard !event.seriesID.isEmpty else { return entries }
        let notes = (try? model.context.fetch(FetchDescriptor<Item>(predicate: ReferenceList.openNotes))) ?? []
        let linked = AgendaEvents.linkedNote(for: event, in: notes)
        var choices: [RowMenuItem] = []
        if let linked {
            choices += [.button("Open \(linked.displayTitle)") { model.open(Opened.item(linked.id)) }, .separator]
        }
        choices += AgendaEvents.meetingNotes(in: notes).map { note in
            .toggle(note.displayTitle, isOn: note.id == linked?.id) {
                model.linkMeeting(note.id == linked?.id ? nil : note, to: event.seriesID)
            }
        }
        choices += [.separator, .button("New Item") { _ = model.newEventItem(for: event) }]
        if let linked {
            choices.append(.button("Unlink") { model.linkMeeting(nil, to: linked.calendarEventID ?? event.seriesID) })
        }
        entries += [.separator, .submenu("Event Item", choices)]
        return entries
    }

}
