import AppKit
import SwiftUI

/// A whole number typed in a small field, right-aligned. Clicking it selects the number, to type
/// over. A number in `range` takes effect as it's typed; on Return or leaving the field, what's
/// there is kept within `range`, or put back when it isn't a number.
struct NumberField: NSViewRepresentable {
    @Binding var value: Int
    let range: ClosedRange<Int>

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> SelectingTextField {
        let field = SelectingTextField()
        field.alignment = .right
        field.bezelStyle = .roundedBezel
        field.font = .figures(.row)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.commit(_:))
        field.integerValue = value
        return field
    }

    func updateNSView(_ field: SelectingTextField, context: Context) {
        context.coordinator.parent = self
        field.isEnabled = context.environment.isEnabled
        if field.currentEditor() == nil, field.integerValue != value { field.integerValue = value }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NumberField

        init(_ parent: NumberField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField, let typed = Int(field.stringValue), parent.range.contains(typed) else {
                return
            }
            parent.value = typed
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            commit(field)
        }

        @objc func commit(_ sender: NSTextField) {
            let typed = Int(sender.stringValue.trimmingCharacters(in: .whitespaces)) ?? parent.value
            let kept = min(max(typed, parent.range.lowerBound), parent.range.upperBound)
            if parent.value != kept { parent.value = kept }
            sender.integerValue = kept
        }
    }
}

/// A text field whose text is all selected when a click puts the cursor in it.
final class SelectingTextField: NSTextField {
    override func mouseDown(with event: NSEvent) {
        let wasEditing = currentEditor() != nil
        super.mouseDown(with: event)
        if !wasEditing { currentEditor()?.selectAll(nil) }
    }
}
