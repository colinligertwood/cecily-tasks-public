import AppKit
import SwiftUI

/// What one of the app's own menu items does, kept as its represented object: what it runs, and,
/// each time AppKit checks the item, as its menu opens or its key is pressed, its name, its tick,
/// and whether it can be chosen.
private final class Command {
    let run: () -> Void
    let named: (() -> String)?
    let isOn: (() -> Bool)?
    let isAllowed: (() -> Bool)?

    init(run: @escaping () -> Void, named: (() -> String)?, isOn: (() -> Bool)?, isAllowed: (() -> Bool)?) {
        self.run = run
        self.named = named
        self.isOn = isOn
        self.isAllowed = isAllowed
    }

    func check(_ item: NSMenuItem) -> Bool {
        if let named { item.title = named() }
        if let isOn { item.state = isOn() ? .on : .off }
        return isAllowed?() ?? true
    }
}

/// What the app's own menu items act on: it runs one when it's chosen, checks it as AppKit asks,
/// and fills the menus that change as they open.
final class MenuCommands: NSObject, NSMenuItemValidation, NSMenuDelegate {
    private var fillers: [ObjectIdentifier: (NSMenu) -> Void] = [:]

    /// A command: `title`, or what `named` says as its menu opens, with `key`, ticked while `isOn`,
    /// greyed out unless `isEnabled`, and doing `run`.
    func item(
        _ title: String, key: KeyboardShortcut? = nil, named: (() -> String)? = nil, isOn: (() -> Bool)? = nil,
        isEnabled: (() -> Bool)? = nil, run: @escaping () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(runCommand(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Command(run: run, named: named, isOn: isOn, isAllowed: isEnabled)
        item.setKey(key)
        return item
    }

    /// `menu`, filled by `fill` now and each time it opens.
    func filling(_ menu: NSMenu, with fill: @escaping (NSMenu) -> Void) -> NSMenu {
        fillers[ObjectIdentifier(menu)] = fill
        menu.delegate = self
        fill(menu)
        return menu
    }

    @objc func runCommand(_ sender: NSMenuItem) {
        (sender.representedObject as? Command)?.run()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        (item.representedObject as? Command)?.check(item) ?? true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        fillers[ObjectIdentifier(menu)]?(menu)
    }
}

extension NSMenuItem {
    /// Gives it `chord` as its key, as the Mac shows and answers it; nothing for nil.
    func setKey(_ chord: KeyboardShortcut?) {
        guard let chord else {
            keyEquivalent = ""
            return
        }
        var mask: NSEvent.ModifierFlags = []
        if chord.modifiers.contains(.command) { mask.insert(.command) }
        if chord.modifiers.contains(.shift) { mask.insert(.shift) }
        if chord.modifiers.contains(.option) { mask.insert(.option) }
        if chord.modifiers.contains(.control) { mask.insert(.control) }
        keyEquivalent = String(chord.key.character)
        keyEquivalentModifierMask = mask
    }

    /// One of the Mac's standard items, sending `action` to the window in front, with `chord`.
    static func standard(_ title: String, _ action: Selector, chord: KeyboardShortcut?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.setKey(chord)
        return item
    }

    /// One of the Mac's standard items, sending `action` to the window in front, which enables
    /// and names it.
    static func standard(_ title: String, _ action: Selector, key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        return item
    }
}

extension NSMenu {
    /// A menu titled `title`, holding `items`.
    convenience init(_ title: String, _ items: [NSMenuItem]) {
        self.init(title: title)
        self.items = items
    }

    /// An item opening this menu, under its title.
    var asItem: NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = self
        return item
    }
}
