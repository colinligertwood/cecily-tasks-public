import SwiftUI

/// Notes' Markdown, drawn as text (`NotesText`) in a view that can't be edited, as tall as it
/// needs at the width it's given, with lines kept as typed. A link in it opens through the
/// environment's `openURL`. On a selected row its text is the selection's text colour.
struct NotesMarkdown: View {
    let markdown: String
    /// How many times the body's size the text is.
    var scale: CGFloat = 1
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.openURL) private var openURL

    var body: some View {
        let isSelected = prominence == .increased
        let text = NotesText.attributed(
            markdown, size: Self.bodySize * scale, color: isSelected ? Self.selectedText : Self.text,
            secondary: isSelected ? Self.selectedText : Self.secondaryText)
        NotesTextView(text: text, open: { openURL($0) })
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NotesMarkdown {
    #if os(macOS)
        /// The colour of text on a selected row.
        static var selectedText: NSColor { .alternateSelectedControlTextColor }
        static var text: NSColor { .labelColor }
        static var secondaryText: NSColor { .secondaryLabelColor }
        static var bodySize: CGFloat { NSFont.preferredFont(forTextStyle: .body).pointSize }
    #else
        static var selectedText: UIColor { .white }
        static var text: UIColor { .label }
        static var secondaryText: UIColor { .secondaryLabel }
        static var bodySize: CGFloat { UIFont.preferredFont(forTextStyle: .body).pointSize }
    #endif
}

#if os(macOS)
    /// Attributed text in a text view that can be selected but not edited, as tall as its lines.
    private struct NotesTextView: NSViewRepresentable {
        let text: NSAttributedString
        let open: (URL) -> Void

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeNSView(context: Context) -> NSTextView {
            let view = NSTextView()
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = false
            view.textContainerInset = .zero
            view.textContainer?.lineFragmentPadding = 0
            view.textContainer?.widthTracksTextView = true
            view.isVerticallyResizable = false
            view.delegate = context.coordinator
            return view
        }

        func updateNSView(_ view: NSTextView, context: Context) {
            context.coordinator.open = open
            if view.textStorage?.isEqual(to: text) != true { view.textStorage?.setAttributedString(text) }
        }

        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
            let width = proposal.width ?? 400
            let bounds = text.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
            return CGSize(width: width, height: ceil(bounds.height))
        }

        final class Coordinator: NSObject, NSTextViewDelegate {
            var open: (URL) -> Void = { _ in }

            func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
                guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return false }
                open(url)
                return true
            }
        }
    }
#else
    /// Attributed text in a text view that can be selected but not edited, as tall as its lines.
    private struct NotesTextView: UIViewRepresentable {
        let text: NSAttributedString
        let open: (URL) -> Void

        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeUIView(context: Context) -> UITextView {
            let view = UITextView()
            view.isEditable = false
            view.isSelectable = true
            view.isScrollEnabled = false
            view.backgroundColor = .clear
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            view.delegate = context.coordinator
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return view
        }

        func updateUIView(_ view: UITextView, context: Context) {
            context.coordinator.open = open
            if view.attributedText != text { view.attributedText = text }
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
            let width = proposal.width ?? 320
            let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            return CGSize(width: width, height: ceil(size.height))
        }

        final class Coordinator: NSObject, UITextViewDelegate {
            var open: (URL) -> Void = { _ in }

            func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
                guard case .link(let url) = textItem.content else { return defaultAction }
                return UIAction { [open] _ in open(url) }
            }
        }
    }
#endif
