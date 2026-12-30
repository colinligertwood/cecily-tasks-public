import AppKit
import CecilyKit

/// A borderless button at the end of a heading, such as Show All: its action's title in
/// the details' figures. It's hidden while it has no action.
final class QuietButton: NSButton {
    private var run: () -> Void = {}

    init() {
        super.init(frame: .zero)
        isBordered = false
        target = self
        action = #selector(clicked)
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    @objc private func clicked() { run() }

    func show(_ action: ItemTableHeader.Action?, color: NSColor) {
        isHidden = action == nil
        guard let action else { return }
        run = action.run
        attributedTitle = NSAttributedString(string: action.title, attributes: [.font: RowStyle.figures, .foregroundColor: color])
        setAccessibilityLabel(action.title)
    }

    /// Puts it with its right edge at `end` and its title on `baseline`.
    func place(endingAt end: CGFloat, baseline: CGFloat) {
        frame.size = fittingSize
        frame.origin = NSPoint(x: max(end - frame.width, 0), y: baseline - firstBaselineOffsetFromTop)
    }
}
