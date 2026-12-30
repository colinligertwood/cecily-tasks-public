import AppKit
import SwiftUI

/// Which of the app's windows is being worked in. A list in a window behind another of the
/// app's windows holds its changes until its own window is key again, or the app has no key
/// window. A panel that works without bringing the app forward, such as quick entry, doesn't
/// put the windows behind it.
@MainActor
enum InFront {
    /// The app's key window.
    static var keyWindow: () -> NSWindow? = { NSApp.keyWindow }

    /// Whether another of the app's windows is key while `window` isn't, and isn't a
    /// non-activating panel.
    static func isBehind(_ window: NSWindow?) -> Bool {
        guard let window, let key = keyWindow(), !key.styleMask.contains(.nonactivatingPanel) else { return false }
        return key !== window
    }

    /// Calls `catchUp` whenever `window` becomes key or the app stops being the one in front;
    /// returns the observers, to remove when they're no longer wanted.
    static func whenInFront(_ window: NSWindow, _ catchUp: @escaping @MainActor () -> Void) -> [NSObjectProtocol] {
        let handler: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { catchUp() } }
        return [
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main, using: handler),
            NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: handler),
        ]
    }
}

/// Tells `found` the window it's in, whenever that changes.
struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.found = found
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.found = found
    }

    final class ReaderView: NSView {
        var found: (NSWindow?) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found(window)
        }
    }
}

/// Which window the model acts on: of the app's windows that show something of their own (the
/// main window, item windows and item panels), the one that last became key. The model takes its
/// state, whose open items opening, going back and the Item menu act on, and whose undo manager
/// edits are registered with for Edit ▸ Undo. When that window closes, the model goes back to the
/// main window's.
@MainActor
enum WindowPaths {
    private static let states = NSMapTable<NSWindow, WindowState>.weakToStrongObjects()
    private static weak var model: AppModel?
    private static var observers: [NSObjectProtocol] = []

    /// Makes `state` the one `window` shows, with the window's undo manager, which the model takes
    /// whenever `window` becomes key, and now when it's key already or the model has no window's
    /// yet.
    static func register(_ window: NSWindow, path state: WindowState, model: AppModel) {
        self.model = model
        let isFirst = model.undoManager == nil
        states.setObject(state, forKey: window)
        if state.undoManager == nil { state.undoManager = window.undoManager }
        observe()
        if window.isKeyWindow || isFirst { follow(window) }
    }

    private static func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { window.map(follow) }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { window.map(closing) }
            },
        ]
    }

    private static func follow(_ window: NSWindow) {
        guard let model, let state = states.object(forKey: window) else { return }
        if state.undoManager == nil { state.undoManager = window.undoManager }
        if model.activeWindow !== state { model.activeWindow = state }
    }

    private static func closing(_ window: NSWindow) {
        guard let model, let state = states.object(forKey: window), model.activeWindow === state else { return }
        model.activeWindow = model.mainWindow
    }
}
