import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Whether items and events open as tabs of one window, kept on the device; on at first.
enum ItemTabs {
    static let key = "opens-items-in-tabs"
    /// What item windows share, and the main window doesn't, to be tabs of one window.
    static let identifier = "items"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    /// Puts `window`, about to open, where an item's window goes: as a tab of the item window in
    /// front, or else the first, while items open in tabs; otherwise cascaded from the last item
    /// window, or centred when there's none.
    @MainActor static func place(_ window: NSWindow) {
        let others = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.tabbingIdentifier == identifier }
        if isOn, let other = others.first(where: \.isKeyWindow) ?? others.first {
            other.addTabbedWindow(window, ordered: .above)
        } else if let last = others.last {
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: last.frame.minX, y: last.frame.maxY)))
        } else {
            window.center()
        }
    }
}

/// Whether item windows open with their inspector shown, kept on the device: shown at first, and
/// as the last item window had it when its inspector was shown or hidden.
enum ItemWindowInspector {
    static let key = "item-window-shows-inspector"

    static var isShown: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// What a window of its own was opened for: an item, or a calendar event by its selection ID.
enum WindowTarget: Codable, Hashable {
    case item(UUID)
    case event(UUID)

    init(_ opened: Opened) {
        switch opened {
        case .item(let id): self = .item(id)
        case .event(let event): self = .event(event.selectionID)
        }
    }

    /// What it opens: the item, or the event while the calendars have it.
    var opened: Opened? {
        switch self {
        case .item(let id): .item(id)
        case .event(let id): CalendarFeed.shared.event(withSelectionID: id).map(Opened.event)
        }
    }
}

/// The windows of items and events opened on their own, one for each, kept while it's open.
@MainActor
enum ItemWindows {
    private static var controllers: [WindowTarget: ItemWindowController] = [:]

    /// Brings `target`'s window forward, opening it when it isn't open: as a tab of the item
    /// window in front while items open in tabs, or else a window of its own.
    static func open(_ target: WindowTarget) {
        guard let model = AppDelegate.model else { return }
        if let controller = controllers[target], let window = controller.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let controller = make(target, model: model)
        guard let window = controller.window else { return }
        ItemTabs.place(window)
        controller.showWindow(nil)
        window.makeFirstResponder(nil)
        NSApp.activate()
    }

    /// `target`'s window while it's open.
    static func window(for target: WindowTarget) -> NSWindow? {
        controllers[target]?.window
    }

    /// `target`'s window, made for the app to bring back as it was when it last quit. An event's is
    /// looked for on `day`.
    static func restore(_ target: WindowTarget, on day: LocalDate?) -> NSWindow? {
        guard let model = AppDelegate.model else { return nil }
        if case .event(let id) = target, let day { CalendarFeed.shared.keep(DayRun(day), for: id) }
        return (controllers[target] ?? make(target, model: model)).window
    }

    private static func make(_ target: WindowTarget, model: AppModel) -> ItemWindowController {
        let controller = ItemWindowController(target: target, model: model)
        controllers[target] = controller
        // The calendar's events on its day are read for as long as the window is open.
        if let event = controller.event { CalendarFeed.shared.keep(DayRun(event.firstDay), for: event.selectionID) }
        return controller
    }

    fileprivate static func closed(_ target: WindowTarget) {
        controllers[target] = nil
        if case .event(let id) = target { CalendarFeed.shared.keep(nil, for: id) }
    }
}

/// The window of one item or event on the Mac: what's open, with its details in its own
/// inspector, beside it in a split view, under a toolbar with the inspector's button. It opens
/// with its inspector as the last one was left (`ItemWindowInspector`). Its title is the item's
/// or event's. It shares tabs with the other item windows, and the app brings it back when it
/// reopens.
final class ItemWindowController: NSWindowController, NSWindowDelegate {
    let target: WindowTarget
    private let path: WindowState?
    private var inspector: NSSplitViewItem?
    private let toolbar: ItemToolbar
    private var observation: NSKeyValueObservation?

    private static let restoredTarget = "target"
    private static let restoredStart = "start"

    /// The event it shows, as it was when the window opened.
    var event: CalendarEvent? {
        if case .event(let event) = path?.root { event } else { nil }
    }

    init(target: WindowTarget, model: AppModel) {
        self.target = target
        path = target.opened.map { WindowState(root: $0) }
        path?.showsInspector = ItemWindowInspector.isShown
        if case .event(let event) = path?.root {
            toolbar = ItemToolbar(event: event, path: path)
        } else {
            toolbar = ItemToolbar(path: path)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.autorecalculatesKeyViewLoop = true
        window.tabbingIdentifier = ItemTabs.identifier
        window.tabbingMode = ItemTabs.isOn ? .preferred : .disallowed
        window.identifier = NSUserInterfaceItemIdentifier("item")
        window.isRestorable = true
        window.restorationClass = ItemWindowRestoration.self
        window.contentMinSize = Spacing.leastOpenWindow
        super.init(window: window)
        window.delegate = self
        if let path, let root = path.root {
            build(root, path: path, model: model, in: window)
        } else {
            window.title = "Not Found"
            window.contentViewController = NSHostingController(rootView: ItemNotFound())
            window.setContentSize(NSSize(width: 900, height: 720))
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    private func build(_ root: Opened, path: WindowState, model: AppModel, in window: NSWindow) {
        let split = ColumnsController()
        split.view.frame = NSRect(origin: .zero, size: window.contentRect(forFrameRect: window.frame).size)
        let page = NSHostingController(
            rootView: StoreContent(model: model, path: path) {
                OpenedPage(opened: root).itemSheets()
            })
        page.sizingOptions = []
        let content = NSSplitViewItem(viewController: page)
        content.minimumThickness = Spacing.minimumListWidth
        let details = NSHostingController(rootView: StoreContent(model: model, path: path) { SelectionInspector() })
        details.sizingOptions = []
        let inspector = NSSplitViewItem(inspectorWithViewController: details)
        inspector.minimumThickness = Spacing.inspectorWidths.lowerBound
        inspector.maximumThickness = Spacing.inspectorWidths.upperBound
        split.addSplitViewItem(content)
        split.addSplitViewItem(inspector)
        inspector.isCollapsed = !path.showsInspector
        window.contentViewController = split
        WindowPaths.register(window, path: path, model: model)
        self.inspector = inspector

        window.toolbar = toolbar.toolbar

        observation = inspector.observe(\.isCollapsed) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.inspectorCollapsed() }
        }
        keepUpdated { [weak self, weak window] in
            guard let self, let window, let path = self.path else { return }
            let shows = path.showsInspector
            if let inspector = self.inspector, inspector.isCollapsed == shows { inspector.animator().isCollapsed = !shows }
            window.title = Self.title(of: root, model: model)
        }
    }

    /// Keeps the window's path, and what the next item window opens with, as the inspector is,
    /// once it's shown or hidden.
    private func inspectorCollapsed() {
        guard let inspector, let path, path.showsInspector == inspector.isCollapsed else { return }
        path.showsInspector = !inspector.isCollapsed
        ItemWindowInspector.isShown = !inspector.isCollapsed
    }

    /// The item's title, or the event's.
    private static func title(of opened: Opened, model: AppModel) -> String {
        switch opened {
        case .item(let id): model.items([id]).first?.displayTitle ?? "Not Found"
        case .event(let event): event.displayTitle
        }
    }

    func windowWillClose(_ notification: Notification) {
        ItemWindows.closed(target)
    }

    func window(_ window: NSWindow, willEncodeRestorableState state: NSCoder) {
        state.encode(try? JSONEncoder().encode(target), forKey: Self.restoredTarget)
        if let event { state.encode(event.start as NSDate, forKey: Self.restoredStart) }
    }

    /// The day the event it was showing starts, or nil for an item.
    static func restoredDay(from state: NSCoder) -> LocalDate? {
        (state.decodeObject(of: NSDate.self, forKey: restoredStart) as Date?).map { LocalDate($0, in: .current) }
    }

    /// What a window the app brings back was showing.
    static func restoredTarget(from state: NSCoder) -> WindowTarget? {
        (state.decodeObject(of: NSData.self, forKey: restoredTarget) as Data?).flatMap { try? JSONDecoder().decode(WindowTarget.self, from: $0) }
    }
}

/// An item window's toolbar: the inspector's button, at its right, and in its middle Notes and
/// Journal, which of the two its page shows, as the window's path has it: an item's, or an
/// event's that the calendar identifies, so it can be linked to a note. An event's has Join
/// before the inspector's button, which joins its video meeting, while it has one and isn't
/// cancelled.
final class ItemToolbar: NSObject, NSToolbarDelegate {
    let toolbar: NSToolbar
    private let event: CalendarEvent?
    private let path: WindowState?
    /// Whether it has Notes and Journal.
    private let hasJournal: Bool
    private let joinItem = NSToolbarItem(itemIdentifier: join)
    private lazy var viewItem = NSToolbarItemGroup(
        itemIdentifier: Self.view, titles: ["Notes", "Journal"], selectionMode: .selectOne, labels: ["Notes", "Journal"], target: self,
        action: #selector(switchedView(_:)))

    private static let join = NSToolbarItem.Identifier("join")
    private static let view = NSToolbarItem.Identifier("view")

    init(event: CalendarEvent? = nil, path: WindowState? = nil) {
        self.event = event
        self.path = path
        hasJournal = event.map { !$0.seriesID.isEmpty } ?? true
        toolbar = NSToolbar(identifier: event == nil ? "item" : "event")
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        if hasJournal {
            toolbar.centeredItemIdentifiers = [Self.view]
            viewItem.toolTip = "Show the notes or the journal"
            keepUpdated { [weak self] in
                guard let self, let path = self.path else { return }
                self.viewItem.selectedIndex = path.showsJournal ? 1 : 0
            }
        }
        guard event != nil else { return }
        joinItem.label = "Join"
        joinItem.image = NSImage(systemSymbolName: "video", accessibilityDescription: "Join")
        joinItem.style = .prominent
        joinItem.target = self
        joinItem.action = #selector(join(_:))
        keepUpdated { [weak self] in self?.update() }
    }

    /// Shows Join while the event has a meeting to join.
    private func update() {
        guard let event else { return }
        let meeting = CalendarFeed.shared.meetingToJoin(event)
        joinItem.isHidden = meeting == nil
        joinItem.toolTip = meeting.map { "Join the \($0.service) meeting" }
    }

    /// Shows the notes or the journal, as chosen.
    @objc private func switchedView(_ sender: NSToolbarItemGroup) {
        let journal = sender.selectedIndex == 1
        guard let path, path.showsJournal != journal else { return }
        path.showsJournal = journal
    }

    @objc private func join(_ sender: Any?) {
        guard let event, let meeting = CalendarFeed.shared.meetingToJoin(event) else { return }
        LinkApps.open(meeting.url)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        (hasJournal ? [.flexibleSpace, Self.view, .flexibleSpace] : [.flexibleSpace]) + (event == nil ? [] : [Self.join])
            + [.inspectorTrackingSeparator, .toggleInspector]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool)
        -> NSToolbarItem?
    {
        switch identifier {
        case Self.join: joinItem
        case Self.view: viewItem
        default: nil
        }
    }
}

/// Brings back the item windows open when the app last quit, as AppKit asks for them.
final class ItemWindowRestoration: NSObject, NSWindowRestoration {
    static func restoreWindow(
        withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder, completionHandler: @escaping (NSWindow?, (any Error)?) -> Void
    ) {
        MainActor.assumeIsolated {
            let window = ItemWindowController.restoredTarget(from: state).flatMap {
                ItemWindows.restore($0, on: ItemWindowController.restoredDay(from: state))
            }
            completionHandler(window, nil)
        }
    }
}
