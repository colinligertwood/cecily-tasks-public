import AppKit
import SwiftData
import SwiftUI
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// The menu bar, as it's built for a store with an area in it.
@MainActor
struct MainMenuTests {
    let model: AppModel
    let commands = MenuCommands()
    let bar: NSMenu

    init() throws {
        model = try Store.open().get().model
        model.context.insert(Area(name: "Home"))
        model.save()
        bar = MainMenu.make(model: model, commands: commands)
    }

    /// Every item of `menu` and of the menus under it.
    private func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items(in:)) ?? []) }
    }

    /// `menu` and every menu under it.
    private func menus(in menu: NSMenu) -> [NSMenu] {
        [menu] + menu.items.compactMap(\.submenu).flatMap(menus(in:))
    }

    @Test func everyChordIsOnOneItem() {
        let all = items(in: bar)
        for command in KeyCommand.all {
            guard let chord = command.chord else { continue }
            let key = NSMenuItem()
            key.setKey(chord)
            let matching = all.filter {
                $0.keyEquivalent == key.keyEquivalent && $0.keyEquivalentModifierMask == key.keyEquivalentModifierMask
            }
            #expect(matching.count == 1, "\(command.name): \(matching.map(\.title))")
        }
    }

    @Test func noMenuHasASeparatorAtAnEndOrTwoTogether() {
        for menu in menus(in: bar) {
            let separators = menu.items.map(\.isSeparatorItem)
            #expect(separators.first != true, "\(menu.title) starts with a separator")
            #expect(separators.last != true, "\(menu.title) ends with a separator")
            #expect(!zip(separators, separators.dropFirst()).contains { $0 && $1 }, "\(menu.title) has two separators together")
        }
    }

    @Test(arguments: [
        ("Cecily Tasks", "terminate:"),
        ("File", "performClose:"),
        ("Edit", "undo:"),
        ("Edit", "redo:"),
        ("Edit", "cut:"),
        ("Edit", "copy:"),
        ("Edit", "paste:"),
        ("Edit", "selectAll:"),
        ("Format", "formatBold:"),
        ("View", "toggleToolbarShown:"),
        ("View", "runToolbarCustomizationPalette:"),
        ("View", "toggleSidebar:"),
        ("View", "toggleInspector:"),
        ("Window", "performMiniaturize:"),
        ("Window", "arrangeInFront:"),
    ])
    func standardItemsGoToTheWindowInFront(menu title: String, action: String) throws {
        let menu = try #require(bar.item(withTitle: title)?.submenu)
        #expect(menu.items.contains { $0.action.map(NSStringFromSelector) == action && $0.target == nil })
    }

    @Test func aSwitchIsTickedWhileItsOn() throws {
        let view = try #require(bar.item(withTitle: "View")?.submenu)
        let showDone = try #require(view.item(withTitle: "Show Done"))
        model.go(to: .actions)
        model.showsDone = false
        #expect(commands.validateMenuItem(showDone))
        #expect(showDone.state == .off)
        model.showsDone = true
        #expect(commands.validateMenuItem(showDone))
        #expect(showDone.state == .on)
        model.go(to: .agenda)
        model.agendaShowsDone = false
        #expect(commands.validateMenuItem(showDone))
        #expect(showDone.state == .off)
    }

    @Test func markAsRaisedActsOnTheRowSelectedInAnOpenMeetingsToRaise() throws {
        let menu = try #require(bar.item(withTitle: "Item")?.submenu)
        let raised = try #require(menu.item(withTitle: "Mark as Raised"))
        let meeting = Item(title: "Stand-up", bucket: .reference)
        meeting.calendarEventID = "series-stand-up"
        let invoice = Item(title: "Invoice", bucket: .action)
        model.context.insert(meeting)
        model.context.insert(invoice)
        _ = Raisings.add([invoice], at: meeting, in: model.context)
        model.save()
        #expect(!commands.validateMenuItem(raised))
        model.activeWindow = WindowState(root: .item(meeting.id))
        model.openSubtasks = [invoice.id]
        #expect(commands.validateMenuItem(raised))
        commands.runCommand(raised)
        #expect(Raisings.isRaised(invoice, at: meeting))
        #expect(commands.validateMenuItem(raised))
        #expect(raised.title == "Mark as Not Raised")
    }

    @Test func anItemCommandIsNamedAndGreyedForWhatsSelected() throws {
        let menu = try #require(bar.item(withTitle: "Item")?.submenu)
        let done = try #require(menu.items.first)
        model.selection = []
        #expect(!commands.validateMenuItem(done))
        let item = Item(title: "Call the plumber", bucket: .action)
        model.context.insert(item)
        model.save()
        model.selection = [item.id]
        #expect(commands.validateMenuItem(done))
        #expect(done.title == ItemAction.done.name(for: [item]))
    }
}
