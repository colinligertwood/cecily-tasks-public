import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The Mac's menu bar, AppKit's: Cecily Tasks, File, Edit, Format, View, Go, Item, Window and
/// Help, with separators only where they're put here. The Mac's standard items send its
/// standard actions to the window in front, which enables and names them, and `MenuCommands`
/// runs the app's own and checks them as AppKit asks. Every key the app adds comes from
/// `KeyCommand`. Without a model, when the store didn't open, it has only the standard menus.
@MainActor
enum MainMenu {
    /// Builds the menu bar and gives it to the app, with its Services, Window and Help menus.
    static func install(model: AppModel?, commands: MenuCommands) {
        let bar = make(model: model, commands: commands)
        NSApp.mainMenu = bar
        NSApp.servicesMenu = bar.items.first?.submenu?.item(withTitle: "Services")?.submenu
        NSApp.windowsMenu = bar.item(withTitle: "Window")?.submenu
        NSApp.helpMenu = bar.item(withTitle: "Help")?.submenu
    }

    static func make(model: AppModel?, commands: MenuCommands) -> NSMenu {
        let menus = Menus(commands: commands)
        var all = [menus.app(model)]
        if let model {
            all += [
                menus.file(model), menus.edit(model), menus.format(), menus.view(model), menus.go(model), menus.item(model),
            ]
        } else {
            all.append(menus.edit(nil))
        }
        all += [menus.window(model), menus.help(model)]
        return NSMenu("Main Menu", all.map(\.asItem))
    }
}

@MainActor
private struct Menus {
    let commands: MenuCommands

    private static let name = AppBrand.tasks.fullName

    func app(_ model: AppModel?) -> NSMenu {
        var items: [NSMenuItem] = [
            commands.item("About \(Self.name)") { AboutWindow.show(for: .tasks) },
            .separator(),
            commands.item("Settings…", key: KeyboardShortcut(","), isEnabled: { model != nil }, run: { SettingsWindow.open() }),
        ]
        if let model {
            items +=
                [.separator()] + review(model) + [
                    .separator(),
                    commands.item("Clear Done Items…") { model.isClearingDone = true },
                    commands.item("Empty Trash…") {
                        model.go(to: .trash)
                        TrashPage.askToEmpty(model)
                    },
                ]
        }
        items += [
            .separator(),
            NSMenu("Services", []).asItem,
            .separator(),
            .standard("Hide \(Self.name)", #selector(NSApplication.hide(_:)), key: "h"),
            .standard("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", [.command, .option]),
            .standard("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            .standard("Quit \(Self.name)", #selector(NSApplication.terminate(_:)), key: "q"),
        ]
        return NSMenu(Self.name, items)
    }

    func file(_ model: AppModel) -> NSMenu {
        NSMenu(
            "File",
            [
                commands.item("New Item", key: KeyCommand.newItem.chord, isEnabled: { model.canAdd }, run: { model.newItem() }),
                commands.item(
                    "New Subtask", key: KeyCommand.newSubtask.chord,
                    named: { model.subtaskTarget?.newSubItemTitle ?? "New Subtask" },
                    isEnabled: { model.subtaskTarget != nil },
                    run: {
                        if let task = model.subtaskTarget { model.newSubtask(of: task) }
                    }),
                commands.item("New Journal Entry", key: KeyCommand.addJournalEntry.chord) { model.writeUpdate() },
                commands.item(
                    "Open", key: KeyCommand.openInWindow.chord, isEnabled: { model.openableInWindow != nil },
                    run: {
                        model.openableInWindow.map { model.openInWindow($0) }
                    }),
                .separator(),
                .standard("Close", #selector(NSWindow.performClose(_:)), key: "w"),
                .separator(),
                commands.item("Export as Markdown…", isEnabled: { model.canExportMarkdown }, run: { model.exportMarkdown() }),
                commands.item("Back Up…") { model.exportAll() },
                commands.item("Restore from Backup…") { model.isChoosingRestore = true },
            ])
    }

    /// The Mac's own editing items, then Search. AppKit adds Writing Tools, AutoFill, Start
    /// Dictation… and Emoji & Symbols itself.
    func edit(_ model: AppModel?) -> NSMenu {
        var items: [NSMenuItem] = [
            .standard("Undo", Selector(("undo:")), key: "z"),
            .standard("Redo", Selector(("redo:")), key: "z", [.command, .shift]),
            .separator(),
            .standard("Cut", #selector(NSText.cut(_:)), key: "x"),
            .standard("Copy", #selector(NSText.copy(_:)), key: "c"),
            .standard("Paste", #selector(NSText.paste(_:)), key: "v"),
            .standard("Delete", #selector(NSText.delete(_:))),
            .standard("Select All", #selector(NSText.selectAll(_:)), key: "a"),
        ]
        if let model {
            items += [
                .separator(),
                commands.item(
                    "Search", key: KeyCommand.search.chord, named: { EditorWebView.withKeyboard == nil ? "Search" : "Find…" },
                    run: {
                        if let editor = EditorWebView.withKeyboard {
                            editor.find(.showFindInterface)
                        } else {
                            model.isSearching = true
                        }
                    }),
                NSMenu(
                    "Find",
                    [
                        Self.finding("Find Next", .nextMatch, KeyCommand.findNext),
                        Self.finding("Find Previous", .previousMatch, KeyCommand.findPrevious),
                        Self.finding("Use Selection for Find", .setSearchString, KeyCommand.useSelectionForFind),
                    ]
                ).asItem,
            ]
        }
        return NSMenu("Edit", items)
    }

    /// One of the Mac's find bar's commands, for the notes or journal entry being written.
    private static func finding(_ title: String, _ action: NSTextFinder.Action, _ key: KeyCommand) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(NSResponder.performTextFinderAction(_:)), keyEquivalent: "")
        item.tag = action.rawValue
        item.setKey(key.chord)
        return item
    }

    /// Sent to the notes editor, so each is greyed out while the notes don't have the keyboard.
    func format() -> NSMenu {
        NSMenu(
            "Format",
            [
                .standard("Bold", #selector(EditorWebView.formatBold(_:)), key: "b"),
                .standard("Italic", #selector(EditorWebView.formatItalic(_:)), key: "i"),
                .standard("Strikethrough", #selector(EditorWebView.formatStrikethrough(_:)), key: "x", [.command, .shift]),
                .standard("Code", #selector(EditorWebView.formatCode(_:))),
                .separator(),
                .standard("Link…", #selector(EditorWebView.formatLink(_:)), key: "k"),
            ])
    }

    /// AppKit adds Enter Full Screen at the end.
    /// Going to a place: each page in the sidebar's order, with ⌘ and its number; Back, from an item's
    /// journal to the day's; and the days the window is on: today, this week or next, those before or
    /// after the ones picked, and any others, with the keyboard, in the calendar's month.
    func go(_ model: AppModel) -> NSMenu {
        let lists: [NSMenuItem] = KeyCommand.lists.compactMap { command in
            command.page.map { page in commands.item(page.rawValue, key: command.chord) { model.go(to: page) } }
        }
        let items: [NSMenuItem] =
            lists + [
                .separator(),
                commands.item(
                    "Back", key: KeyCommand.back.chord, isEnabled: { model.page == .journal && model.journalItem != nil },
                    run: { model.journalItem = nil }),
                .separator(),
                commands.item("Today", isEnabled: { model.canPickToday }, run: { model.pickToday() }),
                commands.item("This Week", run: { model.pick(AppModel.week(of: model.today)) }),
                commands.item("Next Week", run: { model.pick(AppModel.week(of: model.today.adding(days: 7))) }),
                commands.item("Previous Day", isEnabled: { model.canStepDays(by: -1) }, run: { model.stepDays(by: -1) }),
                commands.item("Next Day", isEnabled: { model.canStepDays(by: 1) }, run: { model.stepDays(by: 1) }),
                commands.item(
                    "Go to Date…", key: KeyCommand.goToDate.chord,
                    run: {
                        MainWindow.open()
                        if let grid = model.mainWindow.monthGrid { grid.window?.makeFirstResponder(grid) }
                    }),
            ]
        return NSMenu("Go", items)
    }

    func view(_ model: AppModel) -> NSMenu {
        let defaults = UserDefaults.standard
        let showsKeyHints = { defaults.object(forKey: KeyHints.key) as? Bool ?? true }
        let zoom = { NotesZoom.clamped(defaults.object(forKey: MarkdownWebEditor.zoomKey) as? Double ?? NotesZoom.actualSize) }
        let items: [NSMenuItem] =
            [
                .standard("Show Toolbar", #selector(NSWindow.toggleToolbarShown(_:)), key: "t", [.command, .option]),
                .standard("Customize Toolbar…", #selector(NSWindow.runToolbarCustomizationPalette(_:))),
                .separator(),
                commands.item(
                    "Show Notes", isOn: { !model.activeWindow.showsJournal }, isEnabled: { Self.isItemWindow(model.activeWindow) },
                    run: { Self.showJournal(false, in: model.activeWindow) }),
                commands.item(
                    "Show Journal", isOn: { model.activeWindow.showsJournal }, isEnabled: { Self.isItemWindow(model.activeWindow) },
                    run: { Self.showJournal(true, in: model.activeWindow) }),
                .separator(),
                .standard("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), chord: KeyCommand.sidebar.chord),
                .standard("Show Inspector", #selector(NSSplitViewController.toggleInspector(_:)), chord: KeyCommand.inspector.chord),
                commands.item("Show Shortcut Hints", isOn: showsKeyHints) { defaults.set(!showsKeyHints(), forKey: KeyHints.key) },
                .separator(),
                commands.item("Show Hidden", isOn: { model.showsHidden }, run: { model.showsHidden.toggle() }),
                commands.item("Show Subtasks", key: KeyCommand.subtasks.chord, isOn: { model.showsSubtasks }, run: { model.showsSubtasks.toggle() }),
                commands.item(
                    "Show Done", isOn: { model.showsDoneHere }, isEnabled: { model.page != .overview }, run: { model.showsDoneHere.toggle() }),
                commands.item("Show Agenda as Board", isOn: { model.agendaAsBoard }, run: { model.agendaAsBoard.toggle() }),
                .separator(),
                commands.item(
                    "Actual Size", key: KeyCommand.actualSize.chord, isEnabled: { zoom() != NotesZoom.actualSize },
                    run: {
                        defaults.set(NotesZoom.actualSize, forKey: MarkdownWebEditor.zoomKey)
                    }),
                commands.item(
                    "Zoom In", key: KeyCommand.zoomIn.chord, isEnabled: { NotesZoom.zoomedIn(from: zoom()) != nil },
                    run: {
                        if let larger = NotesZoom.zoomedIn(from: zoom()) { defaults.set(larger, forKey: MarkdownWebEditor.zoomKey) }
                    }),
                commands.item(
                    "Zoom Out", key: KeyCommand.zoomOut.chord, isEnabled: { NotesZoom.zoomedOut(from: zoom()) != nil },
                    run: {
                        if let smaller = NotesZoom.zoomedOut(from: zoom()) { defaults.set(smaller, forKey: MarkdownWebEditor.zoomKey) }
                    }),
            ]
        return NSMenu("View", items)
    }

    /// Whether `path` is the window of an item, or of an event the calendar identifies, which
    /// shows its notes or its journal.
    private static func isItemWindow(_ path: WindowState) -> Bool {
        switch path.root {
        case .item: true
        case .event(let event): !event.seriesID.isEmpty
        case nil: false
        }
    }

    /// Shows the item's journal, or its notes, in its window.
    private static func showJournal(_ journal: Bool, in path: WindowState) {
        path.showsJournal = journal
    }

    /// The area's choices (`ListChoices.areas`), the one the lists show ticked; filled as it opens.
    /// What can be done to the open item or the selected rows, each named for them and greyed out
    /// where it doesn't apply.
    func item(_ model: AppModel) -> NSMenu {
        let action = { (action: ItemAction, key: KeyCommand?) -> NSMenuItem in
            commands.item(
                action.name(for: []), key: key?.chord, named: { action.name(for: model.commandItems) },
                isEnabled: { model.can(action, model.commandItems) }, run: { model.perform(action, model.commandItems) })
        }
        return NSMenu(
            "Item",
            [
                action(.done, KeyCommand.done),
                action(.today, KeyCommand.today),
                commands.item(
                    Raisings.markName(isRaised: false),
                    named: {
                        model.raisingCommand.map { command in
                            Raisings.markName(isRaised: command.items.allSatisfy { Raisings.isRaised($0, at: command.meeting) })
                        }
                            ?? Raisings.markName(isRaised: false)
                    },
                    isEnabled: { model.raisingCommand != nil },
                    run: {
                        if let command = model.raisingCommand { model.toggleRaised(command.items, at: command.meeting) }
                    }),
                .separator(),
                action(.move(.waiting), KeyCommand.toWaiting),
                action(.move(.inbox), KeyCommand.toInbox),
                action(.move(.action), KeyCommand.toActions),
                action(.move(.someday), KeyCommand.toSomeday),
                action(.move(.reference), KeyCommand.toReference),
                action(.trash, KeyCommand.trash),
                action(.putBack, nil),
                .separator(),
                action(.arrange(.up), KeyCommand.moveUp),
                action(.arrange(.down), KeyCommand.moveDown),
                action(.arrange(.intoAbove), KeyCommand.intoAbove),
                action(.arrange(.outOfTask), KeyCommand.outOfTask),
                commands.item(
                    "Move to Previous Column", key: KeyCommand.columnLeft.chord, isEnabled: { model.boardMoves?.can(-1) == true },
                    run: { _ = model.boardMoves?.move(-1) }),
                commands.item(
                    "Move to Next Column", key: KeyCommand.columnRight.chord, isEnabled: { model.boardMoves?.can(1) == true },
                    run: { _ = model.boardMoves?.move(1) }),
                .separator(),
                details(model).asItem,
                action(.showNow, nil),
                action(.skip, nil),
                .separator(),
                action(.activate, nil),
                action(.nudge, nil),
                action(.takeBack, nil),
                action(.drop, nil),
                .separator(),
                action(.addAttachment, nil),
                commands.item("Delete Entry", isEnabled: { model.activeWindow.entry != nil }, run: { model.deleteOpenEntry() }),
                action(.copyOpenSubtasks, nil),
            ])
    }

    /// Each detail, opening its editor, greyed out when the open item or the selected rows don't
    /// all have it.
    private func details(_ model: AppModel) -> NSMenu {
        var items: [NSMenuItem] = []
        for group in KeyCommand.details {
            // A menu item can be in a menu only once, so each group has a separator of its own.
            if !items.isEmpty { items.append(.separator()) }
            items += group.map { command in
                commands.item(
                    command.menuTitle, key: command.chord, isEnabled: { command.detail.map(model.canEdit) ?? false },
                    run: {
                        if let request = command.detail { model.edit(request) }
                    })
            }
        }
        return NSMenu("Details", items)
    }

    /// The weekly review, in the app menu: Start Review, which is Finish Review while one is open,
    /// then Mark as Reviewed, Previous List and Next List, greyed out unless a review is open.
    private func review(_ model: AppModel) -> [NSMenuItem] {
        [
            commands.item(
                "Start Review", named: { model.isReviewing ? "Finish Review" : "Start Review" },
                run: {
                    if model.isReviewing { model.finishReview() } else { model.startReview() }
                }),
            commands.item(
                "Mark as Reviewed", isEnabled: { model.isReviewing && model.page.reviewList != nil }, run: { model.markReviewed(model.page) }),
            commands.item(
                "Previous List", isEnabled: { model.isReviewing && model.previousReviewPage != nil },
                run: {
                    if let page = model.previousReviewPage { model.go(to: page) }
                }),
            commands.item(
                "Next List", isEnabled: { model.isReviewing && model.nextReviewPage != nil },
                run: {
                    if let page = model.nextReviewPage { model.go(to: page) }
                }),
        ]
    }

    /// AppKit adds its own arranging items and the list of windows.
    func window(_ model: AppModel?) -> NSMenu {
        var items: [NSMenuItem] = [
            .standard("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"),
            .standard("Zoom", #selector(NSWindow.performZoom(_:))),
        ]
        if model != nil { items += [.separator(), commands.item(Self.name) { MainWindow.open() }] }
        items += [.separator(), .standard("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))]
        return NSMenu("Window", items)
    }

    /// AppKit adds Help's search.
    func help(_ model: AppModel?) -> NSMenu {
        guard let model else { return NSMenu("Help", []) }
        return NSMenu("Help", [commands.item("Keyboard Shortcuts", key: KeyCommand.card.chord) { model.showsKeyCard = true }])
    }
}
