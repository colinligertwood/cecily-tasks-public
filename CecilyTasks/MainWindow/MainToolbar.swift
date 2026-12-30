import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// The main window's toolbar: to start with, the sidebar's button and New Item, and over the calendar,
/// Today. The area the lists are narrowed to, the switches for subtasks and what's done, New Journal
/// Entry, the search field, and what search is narrowed to can be added. The search field also shows
/// while there's a search, which Edit ▸ Search (⌘F) starts. The toolbar can be customized, and keeps
/// how it was.
final class MainToolbar: NSObject, NSToolbarDelegate, NSSearchFieldDelegate, NSMenuDelegate, NSToolbarItemValidation {
    let toolbar = NSToolbar(identifier: "main-8")
    private let model: AppModel

    private static let newItem = NSToolbarItem.Identifier("newItem")
    private static let newJournalEntry = NSToolbarItem.Identifier("newJournalEntry")
    private static let today = NSToolbarItem.Identifier("today")
    private static let area = NSToolbarItem.Identifier("area")
    private static let search = NSToolbarItem.Identifier("search")
    private static let searchFilter = NSToolbarItem.Identifier("searchFilter")
    private static let subtasksSwitch = NSToolbarItem.Identifier("subtasksSwitch")
    private static let doneSwitch = NSToolbarItem.Identifier("doneSwitch")

    private let newItemButton = NSToolbarItem(itemIdentifier: newItem)
    private let newEntryButton = NSToolbarItem(itemIdentifier: newJournalEntry)
    private let todayButton = NSToolbarItem(itemIdentifier: today)
    private let areaMenu = NSMenuToolbarItem(itemIdentifier: area)
    private let searchItem = NSSearchToolbarItem(itemIdentifier: search)
    private let filterMenu = NSMenuToolbarItem(itemIdentifier: searchFilter)
    private lazy var subtasksItem = Self.toggle(Self.subtasksSwitch, target: self, action: #selector(switchedSubtasks(_:)))
    private lazy var doneItem = Self.toggle(Self.doneSwitch, target: self, action: #selector(switchedDone(_:)))
    /// Each view switch's symbol and name.
    private static let switches: [NSToolbarItem.Identifier: (symbol: String, label: String)] = [
        subtasksSwitch: ("list.bullet.indent", "Subtasks"), doneSwitch: ("checkmark.circle", "Done"),
    ]

    /// The search field's widest.
    private static let searchWidth: CGFloat = 180

    /// The last searches, newest first, kept on the device.
    private static let recentKey = "recent-searches"

    /// Names of toolbars the app no longer makes, whose layouts AppKit kept in the app's defaults.
    private static let unusedNames = ["main", "main-2", "main-3", "main-4", "main-5", "main-6", "main-7"]

    init(model: AppModel) {
        self.model = model
        super.init()
        for name in Self.unusedNames { UserDefaults.standard.removeObject(forKey: "NSToolbar Configuration \(name)") }
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        toolbar.centeredItemIdentifiers = [Self.search]
        setUpItems()
        keepUpdated { [weak self] in self?.update() }
        keepUpdated { [weak self] in self?.rememberOnOpening() }
    }

    // MARK: Items

    /// The sidebar's button at the left, then New Item at the list's right, and Today over the
    /// calendar. The rest are added from Customize Toolbar…, and Search shows while a search is open (`showSearchWhileSearching`).
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.newItem, .inspectorTrackingSeparator, .flexibleSpace, Self.today]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar, .sidebarTrackingSeparator, Self.newItem, Self.newJournalEntry, Self.area, Self.search, Self.searchFilter,
            Self.subtasksSwitch,
            Self.doneSwitch, .inspectorTrackingSeparator, Self.today, .space, .flexibleSpace,
        ]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool)
        -> NSToolbarItem?
    {
        guard flag else { return paletteItem(identifier) }
        return switch identifier {
        case Self.newItem: newItemButton
        case Self.newJournalEntry: newEntryButton
        case Self.today: todayButton
        case Self.area: areaMenu
        case Self.search: searchItem
        case Self.searchFilter: filterMenu
        case Self.subtasksSwitch: subtasksItem
        case Self.doneSwitch: doneItem
        default: nil
        }
    }

    /// A view switch for the toolbar: a toggle button with the switch's symbol and name.
    private static func toggle(_ identifier: NSToolbarItem.Identifier, target: AnyObject?, action: Selector?) -> NSToolbarItemGroup {
        let shown = switches[identifier]
        let item = NSToolbarItemGroup(
            itemIdentifier: identifier, images: [symbol(shown?.symbol ?? "circle")].compactMap { $0 }, selectionMode: .selectAny,
            labels: [shown?.label ?? ""], target: target, action: action)
        item.label = shown?.label ?? ""
        item.autovalidates = false
        return item
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    /// Gives `item` its look for its place in the toolbar: its symbol, label and style. The
    /// toolbar's own items and the customization palette's are dressed alike.
    private static func dress(_ item: NSToolbarItem) {
        let look: (symbol: String?, label: String)? =
            switch item.itemIdentifier {
            case newItem: ("plus", "New Item")
            case newJournalEntry: ("square.and.pencil", "New Journal Entry")
            case today: (nil, "Today")
            case area: (ItemField.area.symbol, "Area")
            case search: (nil, "Search")
            case searchFilter: ("line.3.horizontal.decrease.circle", "Filter")
            default: nil
            }
        guard let look else { return }
        item.label = look.label
        if let name = look.symbol { item.image = symbol(name) }
        if [newItem, newJournalEntry, today].contains(item.itemIdentifier) { item.isBordered = true }
        if item.itemIdentifier == today { item.title = look.label }
        (item as? NSMenuToolbarItem)?.showsIndicator = false
        (item as? NSSearchToolbarItem)?.preferredWidthForSearchField = searchWidth
    }

    /// An item for the customization palette to show for `identifier`, apart from the toolbar's own.
    private func paletteItem(_ identifier: NSToolbarItem.Identifier) -> NSToolbarItem? {
        let item: NSToolbarItem
        switch identifier {
        case Self.newItem, Self.newJournalEntry, Self.today: item = NSToolbarItem(itemIdentifier: identifier)
        case Self.area, Self.searchFilter:
            item = NSMenuToolbarItem(itemIdentifier: identifier)
        case Self.search: item = NSSearchToolbarItem(itemIdentifier: identifier)
        case Self.subtasksSwitch, Self.doneSwitch:
            return Self.toggle(identifier, target: nil, action: nil)
        default:
            return nil
        }
        Self.dress(item)
        return item
    }

    private func setUpItems() {
        for item in [newItemButton, newEntryButton, todayButton, areaMenu, searchItem, filterMenu] as [NSToolbarItem] { Self.dress(item) }
        newItemButton.target = self
        newItemButton.action = #selector(newItem(_:))
        newEntryButton.target = self
        newEntryButton.action = #selector(newJournalEntry(_:))
        todayButton.target = self
        todayButton.action = #selector(goToToday(_:))
        todayButton.autovalidates = false
        todayButton.toolTip = "Go to today"

        areaMenu.menu = NSMenu(title: "Area")
        areaMenu.menu.delegate = self

        let field = SearchField()
        field.arrived = { [weak self] in self?.takeCursorIfAsked() }
        field.placeholderString = "Search"
        field.sendsSearchStringImmediately = true
        field.delegate = self
        field.target = self
        field.action = #selector(searchChanged(_:))
        field.searchMenuTemplate = Self.recentsMenu
        field.recentSearches = Self.recent
        searchItem.searchField = field
        searchItem.preferredWidthForSearchField = Self.searchWidth
        field.widthAnchor.constraint(lessThanOrEqualToConstant: Self.searchWidth).isActive = true

        filterMenu.menu = NSMenu(title: "Filter")
        filterMenu.menu.delegate = self
    }

    /// Brings the items up to date with the model, which calls it again whenever what it read
    /// changes.
    private func update() {
        let keys = UserDefaults.standard.object(forKey: KeyHints.key) as? Bool ?? true
        // The words, with the command's key after them while shortcut hints are shown.
        let tip = { (words: String, command: KeyCommand) in
            guard keys, let chord = command.chord else { return words }
            return "\(words) (\(KeyCommand.label(chord)))"
        }
        newItemButton.toolTip = tip("New Item", .newItem)
        newEntryButton.toolTip = tip("New Journal Entry", .addJournalEntry)
        todayButton.isEnabled = model.canPickToday

        let area = model.area.flatMap { id in areas.first { $0.id == id } }
        areaMenu.image = NSImage(systemSymbolName: ItemField.area.symbol + (area == nil ? "" : ".fill"), accessibilityDescription: "Area")
        areaMenu.toolTip = area.map { "Showing \($0.name) only" } ?? "Show one area only"

        let field = searchItem.searchField
        if field.stringValue != model.searchText { field.stringValue = model.searchText }
        searchItem.toolTip = tip("Search", .search)
        showSearchWhileSearching()
        if model.isSearching { takeCursorIfAsked() }

        filterMenu.isHidden = model.isSearchEmpty
        let narrowed = model.searchFilter.isOn
        filterMenu.image = NSImage(
            systemSymbolName: narrowed ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
            accessibilityDescription: "Filter")
        filterMenu.toolTip = narrowed ? "Search is narrowed" : "Narrow the search"

        subtasksItem.setSelected(model.showsSubtasks, at: 0)
        subtasksItem.subitems.first?.toolTip = tip("Show or hide every task's subtasks", .subtasks)
        doneItem.setSelected(model.showsDoneHere, at: 0)
        doneItem.subitems.first?.toolTip = "\(model.showsDoneHere ? "Hide" : "Show") what's done today"
        doneItem.subitems.first?.isEnabled = model.page != .overview
    }

    private var areas: [Area] {
        (try? model.context.fetch(FetchDescriptor<Area>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    }

    // MARK: Actions

    @objc private func newItem(_ sender: Any?) {
        model.newItem(in: model.page)
    }

    @objc private func newJournalEntry(_ sender: Any?) {
        model.writeUpdate()
    }

    @objc private func goToToday(_ sender: Any?) {
        model.pickToday()
    }

    /// Puts the cursor in the search field while search is asked for, once the field is in the
    /// window.
    private func takeCursorIfAsked() {
        let field = searchItem.searchField
        guard model.isSearching, field.currentEditor() == nil, field.window != nil else { return }
        searchItem.beginSearchInteraction()
    }

    @objc private func switchedSubtasks(_ sender: NSToolbarItemGroup) {
        if model.showsSubtasks != sender.isSelected(at: 0) { model.showsSubtasks = sender.isSelected(at: 0) }
    }

    @objc private func switchedDone(_ sender: NSToolbarItemGroup) {
        if model.showsDoneHere != sender.isSelected(at: 0) { withAnimation { model.showsDoneHere = sender.isSelected(at: 0) } }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        item.itemIdentifier != Self.newItem || model.page != .trash
    }

    // MARK: Menus

    /// Fills a toolbar menu as it opens. The toolbar shows its menus as pull-downs, whose first
    /// item is the button's own and isn't listed, so each starts with an empty one.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(NSMenuItem())
        if menu === areaMenu.menu {
            fill(menu, with: ListChoices.areas(model))
        } else if menu === filterMenu.menu {
            fillFilter(menu)
        }
    }

    /// Adds `choices` to `menu`, ticked while chosen, each with its symbol and key, and a line
    /// before each that starts a group.
    private func fill(_ menu: NSMenu, with choices: [ListChoice]) {
        for choice in choices {
            if choice.startsGroup { menu.addItem(.separator()) }
            let item = NSMenuItem.closure(choice.name, action: choice.choose)
            item.state = choice.isChosen() ? .on : .off
            item.image = choice.symbol.flatMap(Self.symbol)
            if let key = choice.key { item.show(key) }
            menu.addItem(item)
        }
    }

    /// Open, done or both; a context, or any; whether it has attachments; and, while it's
    /// narrowed, Clear Filters.
    private func fillFilter(_ menu: NSMenu) {
        let filter = model.searchFilter
        let statuses: [(String, ItemSearch.Filter.Status)] = [("Open and Done", .any), ("Open", .open), ("Done", .done)]
        for (name, status) in statuses {
            let item = NSMenuItem.closure(name) { [weak self] in self?.model.searchFilter.status = status }
            item.state = filter.status == status ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let any = NSMenuItem.closure("Any Context") { [weak self] in self?.model.searchFilter.context = nil }
        any.state = filter.context == nil ? .on : .off
        menu.addItem(any)
        let contexts = (try? model.context.fetch(FetchDescriptor<Context>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        for context in contexts where !context.isHidden || context.id == filter.context {
            let item = NSMenuItem.closure(context.name) { [weak self] in self?.model.searchFilter.context = context.id }
            item.image = NSImage(
                systemSymbolName: context.symbol.isEmpty ? ItemField.contexts.symbol : context.symbol, accessibilityDescription: nil)
            item.state = filter.context == context.id ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let attachments = NSMenuItem.closure("Has Attachments") { [weak self] in self?.model.searchFilter.hasAttachments.toggle() }
        attachments.state = filter.hasAttachments ? .on : .off
        menu.addItem(attachments)
        if filter.isOn {
            menu.addItem(.separator())
            menu.addItem(.closure("Clear Filters") { [weak self] in self?.model.searchFilter = ItemSearch.Filter() })
        }
    }

    // MARK: Search

    /// Whether Search was put in the toolbar for a search, not being there already.
    private var addedSearch = false

    /// Puts Search in the toolbar, before Today, while a search is open or has
    /// words, when it isn't there already, and takes it out again once the search is over.
    private func showSearchWhileSearching() {
        let wanted = model.isSearching || !model.searchText.isEmpty
        let index = toolbar.items.firstIndex { $0.itemIdentifier == Self.search }
        if wanted, index == nil {
            let at = toolbar.items.firstIndex { $0.itemIdentifier == Self.today } ?? toolbar.items.count
            addedSearch = true
            toolbar.insertItem(withItemIdentifier: Self.search, at: at)
            DispatchQueue.main.async { [weak self] in self?.takeCursorIfAsked() }
        } else if !wanted, addedSearch, let index {
            addedSearch = false
            toolbar.removeItem(at: index)
        }
    }

    /// The clear button, and a recent search chosen from the menu.
    @objc private func searchChanged(_ field: NSSearchField) {
        if model.searchText != field.stringValue { model.searchText = field.stringValue }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        if !model.isSearching { model.isSearching = true }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        model.searchText = field.stringValue
    }

    /// Closes search once the field has lost the cursor: a click in the field ends its editing
    /// and starts it again.
    func controlTextDidEndEditing(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.isSearching, self.searchItem.searchField.currentEditor() == nil else { return }
            self.model.isSearching = false
        }
    }

    /// Return remembers the search; Escape empties the field and gives up the cursor.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            remember()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            model.searchText = ""
            searchItem.endSearchInteraction()
            return true
        default:
            return false
        }
    }

    /// The item last opened, to remember the search when another one is.
    private var opened: UUID?

    /// Remembers the search when an item it found is opened.
    private func rememberOnOpening() {
        let item = model.openItem
        defer { opened = item }
        guard let item, item != opened else { return }
        remember()
    }

    /// Remembers the words searched for, when there are some.
    private func remember() {
        guard !model.isSearchEmpty else { return }
        let recent = RecentSearches.adding(model.searchText, to: Self.recent)
        UserDefaults.standard.set(recent.joined(separator: "\n"), forKey: Self.recentKey)
        searchItem.searchField.recentSearches = recent
    }

    private static var recent: [String] {
        (UserDefaults.standard.string(forKey: recentKey) ?? "").split(separator: "\n").map(String.init)
    }

    /// The field's menu: the last searches, or a line saying there are none.
    private static var recentsMenu: NSMenu {
        let menu = NSMenu(title: "Recent Searches")
        let title = NSMenuItem(title: "Recent Searches", action: nil, keyEquivalent: "")
        title.tag = NSSearchField.recentsTitleMenuItemTag
        let recents = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        recents.tag = NSSearchField.recentsMenuItemTag
        let none = NSMenuItem(title: "No Recent Searches", action: nil, keyEquivalent: "")
        none.tag = NSSearchField.noRecentsMenuItemTag
        menu.items = [title, recents, none]
        return menu
    }
}

/// The toolbar's search field, which says when it's put in a window.
private final class SearchField: NSSearchField {
    var arrived: () -> Void = {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { arrived() }
    }
}
