import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The Mac app's one main window, without tabs. AppKit asks for it as the app starts and when the
/// Dock icon is clicked with no window open (`AppDelegate.applicationOpenUntitledFile`). Closing it
/// leaves the app running, for quick entry's shortcut, and the Window menu, quick entry's ⌘O and a
/// clicked notification open it again.
enum MainWindow {
    static let id = "main"

    /// Its controller, made the first time it opens and kept while it's closed.
    @MainActor private static var controller: MainWindowController?

    /// The main window while it's open, showing or minimised in the Dock.
    @MainActor static var window: NSWindow? {
        controller?.window.flatMap { $0.isVisible || $0.isMiniaturized ? $0 : nil }
    }

    /// Brings the window to the front, out of the Dock when it's minimised there, and the app
    /// with it, opening it when it isn't open.
    @MainActor static func open() {
        let controller = controller ?? MainWindowController(store: AppDelegate.store)
        self.controller = controller
        if let window = controller.window, window.isMiniaturized { window.deminiaturize(nil) }
        controller.showWindow(nil)
        NSApp.activate()
    }
}

/// The main window: the sidebar, the list and the calendar side by side in AppKit's split view,
/// under the window's toolbar (`MainToolbar`). The list and the calendar are AppKit's (`ListColumn`,
/// `CalendarColumn`), and the sidebar's content SwiftUI. The sidebar is shown or hidden as the View
/// menu says, and remembered; the calendar always shows. The window's title is the list's name, and the
/// list gives it its subtitle. The sidebar sets its own smallest size, and the window's follows from
/// the columns'.
final class MainWindowController: NSWindowController {
    private var sidebar: NSSplitViewItem?
    private var toolbar: MainToolbar?
    private var observations: [NSKeyValueObservation] = []

    /// A window for `store`'s lists, or for why it couldn't be opened.
    init(store: Result<AppModel, Error>?) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.firstSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.identifier = NSUserInterfaceItemIdentifier(MainWindow.id)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.autorecalculatesKeyViewLoop = true
        window.title = "Cecily Tasks"
        super.init(window: window)
        // The window takes its place first, so its columns are first laid out at their widths.
        if !window.setFrameUsingName(Self.frameName) {
            window.setContentSize(Self.firstSize)
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        switch store {
        case .success(let model):
            build(model, in: window)
        case .failure(let error):
            showFailure(error, in: window)
        case nil:
            break
        }
    }

    private static let frameName = "MainWindow"
    /// The window's size the first time it opens, with room for the calendar beside the list.
    private static let firstSize = NSSize(width: 1280, height: 820)

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// Shows why the store couldn't be opened, in a window as large as it was, or as its smallest.
    private func showFailure(_ error: Error, in window: NSWindow) {
        let size = window.contentRect(forFrameRect: window.frame).size
        let least = Spacing.leastOpenWindow
        let page = NSHostingController(
            rootView: EmptyList("Your tasks won't open", symbol: "exclamationmark.triangle", description: error.localizedDescription).notAList())
        page.sizingOptions = []
        window.contentMinSize = least
        window.contentViewController = page
        window.setContentSize(NSSize(width: max(size.width, least.width), height: max(size.height, least.height)))
    }

    private func build(_ model: AppModel, in window: NSWindow) {
        let split = ColumnsController()
        split.view.frame = NSRect(origin: .zero, size: window.contentRect(forFrameRect: window.frame).size)
        let sidebarColumn = Self.column(SidebarColumn(), model)
        sidebarColumn.sizingOptions = .minSize
        let sidebar = NSSplitViewItem(sidebarWithViewController: sidebarColumn)
        let list = NSSplitViewItem(viewController: ListColumn(model: model))
        list.minimumThickness = Spacing.minimumListWidth
        let calendar = NSSplitViewItem(inspectorWithViewController: CalendarColumn(model: model))
        calendar.minimumThickness = Spacing.calendarWidths.lowerBound
        calendar.maximumThickness = Spacing.calendarWidths.upperBound
        calendar.canCollapseFromWindowResize = false
        for item in [sidebar, list, calendar] { split.addSplitViewItem(item) }
        split.splitView.autosaveName = "MainWindowColumns"
        sidebar.isCollapsed = UserDefaults.standard.bool(forKey: SidebarHidden.key)
        // The widths kept can have it hidden.
        calendar.isCollapsed = false
        calendar.canCollapse = false
        window.contentViewController = split
        WindowPaths.register(window, path: model.mainWindow, model: model)
        self.sidebar = sidebar

        let toolbar = MainToolbar(model: model)
        window.toolbar = toolbar.toolbar
        self.toolbar = toolbar

        observations = [
            sidebar.observe(\.isCollapsed) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.sidebarCollapsed() }
            }
        ]
        keepUpdated { [weak window] in window?.title = model.windowTitle }
    }

    /// Remembers whether the sidebar is hidden, once it's shown or hidden, for the window to open
    /// with next time.
    private func sidebarCollapsed() {
        guard let sidebar, UserDefaults.standard.bool(forKey: SidebarHidden.key) != sidebar.isCollapsed else { return }
        UserDefaults.standard.set(sidebar.isCollapsed, forKey: SidebarHidden.key)
    }

    /// A column of the window showing `view`, with the store's model and the main window's path,
    /// sized by the split view.
    private static func column(_ view: some View, _ model: AppModel) -> NSHostingController<some View> {
        let controller = NSHostingController(rootView: StoreContent(model: model) { view })
        controller.sizingOptions = []
        return controller
    }
}

/// `content` with the store's model, its sync and container, and its window's state, the main
/// window's unless it's another's, its links opening in the apps chosen for them (`LinkApps`):
/// how every SwiftUI view in AppKit is hosted. A page or a list is made afresh when the Share
/// Sheet has added to the store, so it reads what was added, and drops in it move rows dragged
/// within the app (`dropsMoveItems()`). With `rebuildsForOutsideSaves` false, for what's typed in,
/// a popover or a pane, which would lose what's typed, it's neither.
struct StoreContent<Content: View>: View {
    let model: AppModel
    var path: WindowState?
    var rebuildsForOutsideSaves = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        if rebuildsForOutsideSaves {
            stored.dropsMoveItems().id(model.outsideRevision)
        } else {
            stored
        }
    }

    private var stored: some View {
        content()
            .environment(model)
            .environment(model.cloudSync)
            .environment(path ?? model.mainWindow)
            .modelContainer(model.container)
            .environment(\.openURL, LinkApps.openAction)
    }
}

/// Calls `apply` now and again each time anything observable it read changes.
@MainActor
func keepUpdated(_ apply: @escaping @MainActor () -> Void) {
    withObservationTracking(apply) {
        Task { @MainActor in keepUpdated(apply) }
    }
}

/// Calls `then` with what `value` reads each time it changes, after it's first read. It
/// runs after the change, outside the observation, so what it reads isn't watched.
@MainActor
func whenChanged<Value: Equatable & Sendable>(_ value: @escaping @MainActor () -> Value, then changed: @escaping @MainActor (Value) -> Void) {
    watchChanges(value, from: value(), changed)
}

@MainActor
private func watchChanges<Value: Equatable & Sendable>(
    _ value: @escaping @MainActor () -> Value, from last: Value, _ changed: @escaping @MainActor (Value) -> Void
) {
    withObservationTracking {
        _ = value()
    } onChange: {
        Task { @MainActor in
            let now = value()
            if now != last { changed(now) }
            watchChanges(value, from: now, changed)
        }
    }
}

extension AppModel {
    /// The main window's title: Search while it searches, Agenda on the Overview, Agenda's board,
    /// and otherwise the page's name. The window's controller sets it, and the pages in SwiftUI
    /// give it as their navigation title, which their hosting controller sets with their subtitle.
    var windowTitle: String {
        guard isSearchEmpty else { return "Search" }
        return page == .overview ? Page.agenda.rawValue : page.rawValue
    }
}
