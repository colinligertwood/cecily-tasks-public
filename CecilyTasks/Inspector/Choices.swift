import AppKit
import CecilyKit
import SwiftUI

/// A short list to choose from, as the Mac's own menu opened under what it's for: each choice
/// ticked while it applies, then after a line `new`, when there is one, and `actions`, such as
/// Unlink.
struct Choices {
    /// A menu saying there are no meetings to raise something at.
    static var noMeetings: Choices { Choices([], note: "No Meetings") }

    struct Choice {
        let name: String
        let isOn: Bool
        let choose: () -> Void

        init(_ name: String, isOn: Bool, choose: @escaping () -> Void) {
            self.name = name
            self.isOn = isOn
            self.choose = choose
        }
    }

    var choices: [Choice]
    var new: Choice?
    var actions: [Choice] = []
    /// What's said in place of the choices when there are none.
    var note: String?
    /// Whether more than one choice can apply at once.
    var takesSeveral = false

    init(_ choices: [Choice], new: Choice? = nil, actions: [Choice] = [], note: String? = nil, takesSeveral: Bool = false) {
        self.choices = choices
        self.new = new
        self.actions = actions
        self.note = note
        self.takesSeveral = takesSeveral
    }

    @MainActor var menu: NSMenu {
        let menu = NSMenu()
        for choice in choices {
            let item = NSMenuItem.closure(choice.name, action: choice.choose)
            item.state = choice.isOn ? .on : .off
            menu.addItem(item)
        }
        if choices.isEmpty, let note { menu.addItem(.closure(note) {}) }
        let after = [new].compactMap(\.self) + actions
        if menu.numberOfItems > 0, !after.isEmpty { menu.addItem(.separator()) }
        for action in after { menu.addItem(.closure(action.name, action: action.choose)) }
        return menu
    }

    /// Opens the menu under `rect` in `view`, as a pop-up button's opens, until a choice is made
    /// or it's closed.
    @MainActor func popUp(under rect: NSRect, in view: NSView) {
        let y = view.isFlipped ? rect.maxY + Spacing.tight : rect.minY - Spacing.tight
        menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: y), in: view)
    }
}

extension View {
    /// Opens `choices`' menu under this view whenever `isPresented` is set, and sets it back once
    /// the menu closes.
    func choiceMenu(isPresented: Binding<Bool>, _ choices: @escaping () -> Choices) -> some View {
        background(ChoiceMenuAnchor(isPresented: isPresented, choices: choices))
    }
}

/// Where a view's choice menu opens from.
private struct ChoiceMenuAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let choices: () -> Choices

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard isPresented, !context.coordinator.isOpen else { return }
        context.coordinator.isOpen = true
        let choices = choices()
        let isPresented = $isPresented
        DispatchQueue.main.async {
            choices.popUp(under: view.bounds, in: view)
            context.coordinator.isOpen = false
            isPresented.wrappedValue = false
        }
    }

    final class Coordinator {
        var isOpen = false
    }
}
