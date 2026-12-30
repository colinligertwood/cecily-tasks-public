import AppKit
import Testing

@testable import CecilyTasks

/// The model acts on the window that last became key among those that show something of their
/// own, with that window's undo, and goes back to the main window's when it closes.
@MainActor
struct WindowPathsTests {
    private static func window() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func theWindowThatBecomesKeyIsTheOneActedOn() throws {
        let model = try Store.open().get().model
        let first = Self.window()
        let second = Self.window()
        let other = Self.window()
        let path = WindowState(root: .item(UUID()))
        WindowPaths.register(first, path: model.mainWindow, model: model)
        WindowPaths.register(second, path: path, model: model)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        #expect(model.activeWindow === path)
        #expect(model.undoManager === second.undoManager)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: other)
        #expect(model.activeWindow === path, "a window that shows nothing of its own, such as a popover's, changes nothing")
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: first)
        #expect(model.activeWindow === model.mainWindow)
        #expect(model.undoManager === first.undoManager)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: second)
        #expect(model.activeWindow === model.mainWindow, "closing the window in front goes back to the main window's")
    }
}
