import AppKit
import Carbon.HIToolbox
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The Mac's floating quick entry panel (`QuickEntryView`), opened from anywhere by a keyboard
/// shortcut, registered with the system, so it works whichever app is in front, and needs no
/// permission; and the journal entry's shortcut, which opens it to write an update, the same way.
@MainActor
final class QuickEntryPanel: NSObject {
    static let shared = QuickEntryPanel()
    static let shortcutKey = "quick-capture-shortcut"
    static let journalShortcutKey = "journal-entry-shortcut"
    /// Where quick capture was switched off before None was a shortcut.
    private static let onKey = "quick-capture-on"

    /// The shortcuts to choose from in Settings, quick entry's (`quickEntry`) and the journal
    /// entry's (`journalEntry`). ⌘Space is Spotlight's while Spotlight's shortcut is on in System
    /// Settings, and ⌘J, chosen for the journal entry, reaches no other app while this one runs.
    enum Shortcut: String, CaseIterable, Identifiable {
        case controlOptionSpace
        case optionSpace
        case controlOptionI
        case commandSpace
        case controlOptionJ
        case optionCommandJ
        case commandJ
        case off

        var id: Self { self }

        /// Quick entry's choices.
        static let quickEntry: [Shortcut] = [.controlOptionSpace, .optionSpace, .controlOptionI, .commandSpace, .off]
        /// The journal entry's choices.
        static let journalEntry: [Shortcut] = [.controlOptionJ, .optionCommandJ, .commandJ, .off]

        var label: String {
            switch self {
            case .controlOptionSpace: "⌃⌥Space"
            case .optionSpace: "⌥Space"
            case .controlOptionI: "⌃⌥I"
            case .commandSpace: "⌘Space"
            case .controlOptionJ: "⌃⌥J"
            case .optionCommandJ: "⌥⌘J"
            case .commandJ: "⌘J"
            case .off: "None"
            }
        }

        /// The shortcut's key code and modifiers. A letter's key is the one that types it in the
        /// keyboard layout in use, or its place on a QWERTY keyboard when no layout types it.
        fileprivate var key: (code: Int, modifiers: Int)? {
            switch self {
            case .controlOptionSpace: (kVK_Space, controlKey | optionKey)
            case .optionSpace: (kVK_Space, optionKey)
            case .controlOptionI: (Self.code(typing: "i", or: kVK_ANSI_I), controlKey | optionKey)
            case .commandSpace: (kVK_Space, cmdKey)
            case .controlOptionJ: (Self.code(typing: "j", or: kVK_ANSI_J), controlKey | optionKey)
            case .optionCommandJ: (Self.code(typing: "j", or: kVK_ANSI_J), optionKey | cmdKey)
            case .commandJ: (Self.code(typing: "j", or: kVK_ANSI_J), cmdKey)
            case .off: nil
            }
        }

        private static func code(typing letter: Character, or qwerty: Int) -> Int {
            LayoutKeys.code(typing: letter) ?? qwerty
        }

        /// Whether macOS has the same keys switched on for a shortcut of its own (System Settings ▸
        /// Keyboard ▸ Keyboard Shortcuts), which gets them first.
        var isTakenByMacOS: Bool {
            guard let key else { return false }
            var found: Unmanaged<CFArray>?
            guard CopySymbolicHotKeys(&found) == noErr, let shortcuts = found?.takeRetainedValue() as? [[String: Any]] else { return false }
            let modifiers = cmdKey | shiftKey | optionKey | controlKey
            return shortcuts.contains { shortcut in
                shortcut[kHISymbolicHotKeyEnabled as String] as? Bool == true && shortcut[kHISymbolicHotKeyCode as String] as? Int == key.code
                    && (shortcut[kHISymbolicHotKeyModifiers as String] as? Int).map { $0 & modifiers } == key.modifiers
            }
        }
    }

    weak var model: AppModel?
    private var panel: NSPanel?
    private var hotKey: EventHotKeyRef?
    private var journalHotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var layoutChanges: NSObjectProtocol?

    static var current: Shortcut {
        UserDefaults.standard.string(forKey: shortcutKey).flatMap(Shortcut.init).flatMap { Shortcut.quickEntry.contains($0) ? $0 : nil }
            ?? .controlOptionSpace
    }

    /// The journal entry's shortcut: ⌃⌥J to start with.
    static var currentJournal: Shortcut {
        UserDefaults.standard.string(forKey: journalShortcutKey).flatMap(Shortcut.init).flatMap {
            Shortcut.journalEntry.contains($0) ? $0 : nil
        } ?? .controlOptionJ
    }

    /// Whether quick capture has a shortcut. It's on at first.
    static var isOn: Bool { current != .off }

    /// Puts the shortcut in place, or takes it away and closes the panel when the shortcut is None.
    /// Quick capture switched off with the old setting becomes None.
    func update() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.onKey) as? Bool == false { defaults.set(Shortcut.off.rawValue, forKey: Self.shortcutKey) }
        defaults.removeObject(forKey: Self.onKey)
        registerShortcut()
        if !Self.isOn { hide() }
    }

    /// Registers the chosen shortcuts, quick entry's and the journal entry's, replacing any
    /// registered before, and again each time another keyboard layout is chosen.
    func registerShortcut() {
        if layoutChanges == nil {
            layoutChanges = LayoutKeys.observeChanges { [weak self] in self?.registerShortcut() }
        }
        for registered in [hotKey, journalHotKey].compactMap(\.self) { UnregisterEventHotKey(registered) }
        hotKey = nil
        journalHotKey = nil
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ in
                    var pressed = EventHotKeyID()
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                    let isJournal = pressed.id == QuickEntryPanel.journalHotKeyID
                    Task { @MainActor in
                        if isJournal { QuickEntryPanel.shared.toggleJournal() } else { QuickEntryPanel.shared.toggle() }
                    }
                    return noErr
                }, 1, &spec, nil, &handler)
        }
        if let key = Self.current.key {
            let id = EventHotKeyID(signature: Self.hotKeySignature, id: 1)
            RegisterEventHotKey(UInt32(key.code), UInt32(key.modifiers), id, GetApplicationEventTarget(), 0, &hotKey)
        }
        if let key = Self.currentJournal.key {
            let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.journalHotKeyID)
            RegisterEventHotKey(UInt32(key.code), UInt32(key.modifiers), id, GetApplicationEventTarget(), 0, &journalHotKey)
        }
    }

    private nonisolated static let hotKeySignature = OSType(0x4354_534B)
    private nonisolated static let journalHotKeyID: UInt32 = 2

    /// Opens the panel to write an update, or closes it while it's writing one: in Cecily Tasks,
    /// about what New Journal Entry writes about (`AppModel.writeUpdate()`), and from any other
    /// app about the day.
    func toggleJournal() {
        if let panel, panel.isVisible, draft.update != nil {
            hide()
            return
        }
        guard let model else { return }
        if NSApp.isActive {
            model.writeUpdate()
        } else {
            write(model.journalUpdate(for: nil), about: model.dayUpdateName)
        }
    }

    /// What's typed in it, kept while it's closed.
    let draft = QuickEntryDraft()
    private var resigning: Any?
    /// The model the panel's view was made for.
    private var shownModel: ObjectIdentifier?

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Closes the panel, which AppKit animates.
    func hide() {
        guard let panel, panel.isVisible else { return }
        panel.close()
    }

    /// Fades the panel in above the middle of the screen with the pointer, as Spotlight's is:
    /// centred across the whole screen, wherever the Dock is, and kept clear of the menu bar and
    /// the Dock. It doesn't bring the app's window forward. `defaults` are the details that aren't
    /// chosen: the Inbox's unless they're given. `page` is the list it's opened from, if it's
    /// opened from one. Its view, and the editor in it, are made once for each store.
    func show(defaults: CaptureDetails = CaptureDetails(), from page: Page? = nil, done: Bool = false) {
        draft.defaults = defaults
        draft.openedFrom = page
        draft.addsDone = done
        draft.update = nil
        present()
    }

    /// Opens the panel, as `show` does, to write `update` for a journal, about what `about` names.
    func write(_ update: JournalUpdate, about: String) {
        draft.update = UpdateTarget(update: update, about: about)
        present()
    }

    /// Adds the update being written to its journal and closes the panel, when it can be added.
    func addUpdate() {
        guard let model, let update = draft.update?.update, model.add(update) else { return }
        hide()
    }

    private func present() {
        guard let model else { return }
        let panel = self.panel ?? makePanel()
        if shownModel != ObjectIdentifier(model) {
            let draft = draft
            let hide: () -> Void = { [weak self] in self?.hide() }
            let content = StoreContent(model: model, rebuildsForOutsideSaves: false) { QuickEntryView(draft: draft, close: hide) }
            panel.contentView = RoundedWindowContent(cornerRadius: QuickEntryView.cornerRadius, content: NSHostingView(rootView: content))
            shownModel = ObjectIdentifier(model)
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? NSSize(width: QuickEntryView.width, height: 420)
        panel.setContentSize(size)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let screen {
            let whole = screen.frame
            let room = screen.visibleFrame
            let x = min(max(whole.midX - size.width / 2, room.minX), room.maxX - size.width)
            let y = min(max(whole.minY + whole.height * 0.62 - size.height / 2, room.minY), room.maxY - size.height)
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        // AppKit fades a utility window out as it closes but shows it at once, so it fades in here.
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        self.panel = panel
    }

    private func makePanel() -> NSPanel {
        let panel = EntryPanel(
            contentRect: NSRect(x: 0, y: 0, width: QuickEntryView.width, height: 420),
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .utilityWindow
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Giving up the keyboard to anything but its own popovers closes it, keeping what's typed.
        resigning = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) {
            [weak self] _ in
            Task { @MainActor in
                guard let panel = self?.panel else { return }
                if let key = NSApp.keyWindow, key === panel || key.parent === panel { return }
                self?.hide()
            }
        }
        return panel
    }
}

/// A panel without a title bar that can still take the keyboard. Wherever the keyboard is in
/// it, ⌘Return adds what's typed and ⌘O closes it and opens the app's window, and Escape, once
/// nothing closer takes it, clears it and closes it; writing an update, Escape closes it and keeps
/// the draft.
private final class EntryPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        let capture = QuickEntryPanel.shared
        if capture.draft.update == nil { capture.draft.clear() }
        capture.hide()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let capture = QuickEntryPanel.shared
        if modifiers == .command, event.charactersIgnoringModifiers == "\r", let model = capture.model {
            if capture.draft.update != nil {
                capture.addUpdate()
            } else {
                capture.draft.add(to: model)
            }
            return true
        }
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "o" {
            QuickEntryPanel.shared.hide()
            MainWindow.open()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
