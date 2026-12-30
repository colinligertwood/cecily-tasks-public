import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// AppKit's text field, which keeps what's typed to itself until it's done: editing ending, for
/// any reason, saves it with `save` when it's changed, as does its view going away or a sync
/// starting. Return saves it and keeps the cursor in it; Escape saves it and gives the keyboard
/// to its window's list, or with none, to what the window starts with. Typed in `kind`'s font, it wraps
/// onto as many lines as it needs along a vertical `axis`.
/// Setting `focusRequest` to true puts the cursor in it, and sets it back. `focusChanged` is told
/// when the cursor goes in and out. With `done`, Return and Escape call it once they've saved.
struct DoneTypingField: NSViewRepresentable {
    let title: String
    let text: String
    var axis: Axis = .horizontal
    var kind: TextKind = .row
    var focusRequest: Binding<Bool>?
    var focusChanged: ((Bool) -> Void)?
    var done: (() -> Void)?
    let save: (String) -> Void

    init(
        _ title: String, text: String, axis: Axis = .horizontal, kind: TextKind = .row,
        focusRequest: Binding<Bool>? = nil, focusChanged: ((Bool) -> Void)? = nil, done: (() -> Void)? = nil, save: @escaping (String) -> Void
    ) {
        self.title = title
        self.text = text
        self.axis = axis
        self.kind = kind
        self.focusRequest = focusRequest
        self.focusChanged = focusChanged
        self.done = done
        self.save = save
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = title
        field.delegate = context.coordinator
        field.font = .text(kind)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        let wraps = axis == .vertical
        field.usesSingleLineMode = !wraps
        field.cell?.wraps = wraps
        field.cell?.isScrollable = !wraps
        field.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        field.maximumNumberOfLines = wraps ? 0 : 1
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.observeSync(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: NSViewRepresentableContext<Self>) {
        if context.coordinator.parent.text != text { context.coordinator.lastSaved = nil }
        context.coordinator.parent = self
        if field.currentEditor() == nil, field.stringValue != text { field.stringValue = text }
        if focusRequest?.wrappedValue == true {
            DispatchQueue.main.async {
                focusRequest?.wrappedValue = false
                field.window?.makeFirstResponder(field)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: NSViewRepresentableContext<Self>) -> CGSize? {
        guard axis == .vertical, let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 0
        return CGSize(width: width, height: ceil(height))
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.saveIfChanged(field)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: DoneTypingField
        /// What was last saved, until the field is given new text, so it isn't saved twice.
        var lastSaved: String?
        private var syncObserver: NSObjectProtocol?

        init(_ parent: DoneTypingField) {
            self.parent = parent
        }

        isolated deinit {
            if let syncObserver { NotificationCenter.default.removeObserver(syncObserver) }
        }

        /// Saves what's being typed before sync runs.
        func observeSync(_ field: NSTextField) {
            syncObserver = NotificationCenter.default.addObserver(forName: .willSync, object: nil, queue: .main) { [weak self, weak field] _ in
                MainActor.assumeIsolated {
                    guard let field else { return }
                    self?.saveIfChanged(field)
                }
            }
        }

        /// Saves what the field has, when it's other than the text it was given, or last saved.
        func saveIfChanged(_ field: NSTextField) {
            let typed = field.currentEditor()?.string ?? field.stringValue
            guard typed != (lastSaved ?? parent.text) else { return }
            lastSaved = typed
            parent.save(typed)
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            parent.focusChanged?(true)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            saveIfChanged(field)
            parent.focusChanged?(false)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let field = control as? NSTextField else { return false }
            switch selector {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)):
                saveIfChanged(field)
                parent.done?()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                if let done = parent.done {
                    saveIfChanged(field)
                    done()
                    return true
                }
                guard let window = field.window else { return false }
                window.makeFirstResponder(ListTableView.list(in: window) ?? window.initialFirstResponder)
                return true
            default:
                return false
            }
        }
    }
}
