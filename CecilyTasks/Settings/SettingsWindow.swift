import AppKit
import SwiftUI

/// The Settings window, AppKit's: a tab in its toolbar for each pane (`SettingsPane`), each a
/// SwiftUI view, the window titled with the pane showing. There's one, made the first time it's
/// opened. It opens at the pane asked for, or else the one last shown, which it remembers under
/// `SettingsPane.key`, as it remembers where it was.
@MainActor
enum SettingsWindow {
    private static var controller: NSWindowController?

    /// Opens the window, or brings it forward, at `pane` when one's given.
    static func open(_ pane: SettingsPane? = nil) {
        guard let model = AppDelegate.model else { return }
        let controller = self.controller ?? make(model)
        self.controller = controller
        if let pane, let tabs = controller.contentViewController as? SettingsTabs { tabs.show(pane) }
        controller.showWindow(nil)
    }

    private static func make(_ model: AppModel) -> NSWindowController {
        let tabs = SettingsTabs()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let tab = pane.tab
            let host = NSHostingController(rootView: SettingsPaneView(pane: pane, model: model))
            host.sizingOptions = .preferredContentSize
            host.title = tab.name
            let item = NSTabViewItem(viewController: host)
            item.label = tab.name
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.name)
            tabs.addTabViewItem(item)
        }
        let remembered = UserDefaults.standard.string(forKey: SettingsPane.key).flatMap(SettingsPane.init) ?? .general
        tabs.show(remembered)
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isRestorable = false
        window.setFrameAutosaveName("Settings")
        return NSWindowController(window: window)
    }
}

/// The Settings window's panes, as tabs, remembering the one chosen.
private final class SettingsTabs: NSTabViewController {
    func show(_ pane: SettingsPane) {
        if let index = SettingsPane.allCases.firstIndex(of: pane) { selectedTabViewItemIndex = index }
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let tabViewItem else { return }
        let index = tabView.indexOfTabViewItem(tabViewItem)
        if SettingsPane.allCases.indices.contains(index) {
            UserDefaults.standard.set(SettingsPane.allCases[index].rawValue, forKey: SettingsPane.key)
        }
    }
}
