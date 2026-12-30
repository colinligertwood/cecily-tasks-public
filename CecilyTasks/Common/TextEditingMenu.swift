import AppKit
import SwiftUI

/// The text commands a context menu over text shows: Cut, Copy, Paste, Delete and Select All,
/// acting on whatever has the cursor in the key window.
struct TextEditingMenu: View {
    static let commands: [(title: String, action: Selector)] = [
        ("Cut", #selector(NSText.cut(_:))),
        ("Copy", #selector(NSText.copy(_:))),
        ("Paste", #selector(NSText.paste(_:))),
        ("Delete", #selector(NSText.delete(_:))),
        ("Select All", #selector(NSText.selectAll(_:))),
    ]

    /// The commands as AppKit menu items, sent to `target`, with Delete and Select All after a
    /// separator.
    static func items(target: AnyObject?) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for (index, command) in commands.enumerated() {
            if index == 3 { items.append(.separator()) }
            let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
            item.target = target
            items.append(item)
        }
        return items
    }

    var body: some View {
        ForEach(Array(Self.commands.enumerated()), id: \.offset) { index, command in
            if index == 3 { Divider() }
            Button(command.title) { NSApp.sendAction(command.action, to: nil, from: nil) }
        }
    }
}
