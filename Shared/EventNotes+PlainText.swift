import SwiftUI
import TasksCore

extension EventNotes {
    /// `notes`' text, without the markup of notes kept as HTML.
    static func plainText(_ notes: String) -> String {
        guard isHTML(notes), let data = notes.data(using: .utf8),
            let text = try? NSAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
                documentAttributes: nil)
        else { return notes }
        return text.string.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
