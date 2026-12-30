import AppKit
import Testing

@testable import CecilyTasks

/// A field saves what's typed when editing ends, once, and only when it's changed.
@MainActor
struct DoneTypingFieldTests {
    final class Saved {
        var values: [String] = []
    }

    @Test func endingEditingSavesAChangeOnce() {
        let saved = Saved()
        let coordinator = DoneTypingField("Title", text: "Old") { saved.values.append($0) }.makeCoordinator()
        let field = NSTextField(string: "Old")
        let ended = Notification(name: NSControl.textDidEndEditingNotification, object: field)
        coordinator.controlTextDidEndEditing(ended)
        #expect(saved.values.isEmpty, "nothing changed")
        field.stringValue = "New"
        coordinator.controlTextDidEndEditing(ended)
        coordinator.controlTextDidEndEditing(ended)
        #expect(saved.values == ["New"], "saved once")
    }
}
