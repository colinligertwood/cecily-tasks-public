import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A label of the table's: one line, cut short, or wrapping onto as many as it needs; when it's
/// cut short, its whole text shows while the pointer rests on it.
final class RowLabel: NSTextField {
    /// How far in from its frame's left edge a label draws its text. Its frame starts this far
    /// before where its text is to start, so its text lines up with the symbols and tags around it,
    /// which start at their frames' edges.
    static let textInset = Spacing.hairline

    convenience init(wraps: Bool) {
        self.init(labelWithString: "")
        isSelectable = false
        self.wraps = wraps
        cell?.truncatesLastVisibleLine = true
        allowsExpansionToolTips = true
    }

    /// Whether it wraps onto as many lines as it needs, rather than being cut short.
    var wraps: Bool {
        get { maximumNumberOfLines == 0 }
        set {
            lineBreakMode = newValue ? .byWordWrapping : .byTruncatingTail
            maximumNumberOfLines = newValue ? 0 : 1
            cell?.wraps = newValue
            cell?.usesSingleLineMode = !newValue
        }
    }

    /// Shows `text` in `font` and `color`, struck through when `struck`.
    func show(_ text: String, font: NSFont, color: NSColor, struck: Bool = false) {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if struck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = lineBreakMode
        attributes[.paragraphStyle] = paragraph
        attributedStringValue = NSAttributedString(string: text, attributes: attributes)
    }

    /// Its height at `width`.
    func height(at width: CGFloat) -> CGFloat {
        ceil(cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 16)
    }

    /// Its width on one line.
    var naturalWidth: CGFloat { ceil(attributedStringValue.size().width) + 4 }
}

/// A flipped view, laid out by hand from the top.
class RowView: NSView {
    override var isFlipped: Bool { true }
}
