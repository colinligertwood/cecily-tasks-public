import AppKit

/// A list's table, for the item lists and the journals. Keys go through the Mac's own key
/// bindings: Return opens what's selected, Delete deletes it, and Escape clears the selection, or
/// with nothing selected goes on to what's behind the list, such as a panel it's in. Copy and
/// Delete in the Edit menu act on what's selected. Each kind of list says what those do.
///
/// A list that takes the keyboard is its window's first control when it appears, and takes the
/// keyboard when nothing more particular has it: a window just opened, or another list it took
/// the place of. The sidebar, a field or the notes keep it. Fields and editors give it the
/// keyboard back on Escape (`list(in:)`).
class ListTableView: NSTableView {
    /// Whether it takes the keyboard as it appears.
    var takesKeyboard = true
    /// The key being interpreted, handed to the table when it isn't one of the list's.
    private var interpreting: NSEvent?

    /// Return, with rows selected.
    func openSelected() {}
    /// Delete, the Delete key and Edit ▸ Delete.
    func deleteSelected() {}
    /// Edit ▸ Copy.
    func copySelected() {}
    /// Escape, while `hasSelection`.
    func clearSelection() { deselectAll(nil) }
    /// Whether Escape has a selection to clear.
    var hasSelection: Bool { !selectedRowIndexes.isEmpty }
    var canCopy: Bool { !selectedRowIndexes.isEmpty }
    var canDelete: Bool { !selectedRowIndexes.isEmpty }
    /// A key binding's command the list handles itself; false for one it doesn't.
    func perform(_ command: Selector) -> Bool { false }
    /// Text typed with the list in front that it handles itself; false for text it doesn't.
    func typed(_ text: String) -> Bool { false }

    /// The list a field or an editor in `window` gives the keyboard back to on Escape: the one
    /// that last took the keyboard there, or else the first that takes it; nil when there's none.
    static func list(in window: NSWindow) -> ListTableView? {
        if let list = window.initialFirstResponder as? ListTableView, list.window === window { return list }
        return window.contentView.flatMap(firstList(in:))
    }

    private static func firstList(in view: NSView) -> ListTableView? {
        if let list = view as? ListTableView, list.takesKeyboard { return list }
        for subview in view.subviews {
            if let found = firstList(in: subview) { return found }
        }
        return nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesKeyboard, let window else { return }
        window.initialFirstResponder = self
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, self.isFree(window.firstResponder) else { return }
            window.makeFirstResponder(self)
        }
    }

    /// Whether `responder` is the window, or a view holding this one, so nothing in particular has
    /// the keyboard.
    private func isFree(_ responder: NSResponder?) -> Bool {
        guard let responder, responder !== self else { return responder == nil }
        if responder === window { return true }
        return (responder as? NSView).map { isDescendant(of: $0) } ?? false
    }

    override func keyDown(with event: NSEvent) {
        interpreting = event
        interpretKeyEvents([event])
        interpreting = nil
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if !selectedRowIndexes.isEmpty { openSelected() }
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteForward(_:)),
            #selector(NSResponder.deleteToBeginningOfLine(_:)):
            deleteSelected()
        case #selector(NSResponder.cancelOperation(_:)):
            cancelOperation(nil)
        default:
            if !perform(selector) { passOn() }
        }
    }

    override func insertText(_ string: Any) {
        if let text = string as? String, typed(text) { return }
        passOn()
    }

    /// Gives the table the key being interpreted, for its own handling, once: a command it's sent
    /// while the key goes on from there, such as the window's when Escape reaches it, doesn't
    /// send the key again.
    private func passOn() {
        guard let event = interpreting else { return }
        interpreting = nil
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if hasSelection {
            clearSelection()
        } else {
            nextResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: sender)
        }
    }

    @objc func copy(_ sender: Any?) {
        copySelected()
    }

    @objc func delete(_ sender: Any?) {
        deleteSelected()
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): canCopy
        case #selector(delete(_:)): canDelete
        default: super.validateUserInterfaceItem(item)
        }
    }
}
