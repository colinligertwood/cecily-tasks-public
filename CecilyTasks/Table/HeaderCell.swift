import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A part's heading: each line a name, in the Section style, or a line under another smaller and
/// grey, starting where its rows' circles do, and its action, when it has one, as a quiet button at
/// its end, or else its note, just after its first line, on that line's baseline. One that isn't the list's first has more room above,
/// setting it apart from the part before it.
final class HeaderCell: TableRowCell {
    static let identifier = NSUserInterfaceItemIdentifier("HeaderCell")

    private var header = ItemTableHeader("")
    private var isFirst = false
    private var lines: [RowLabel] = []
    private let button = QuietButton()
    private let note = RowLabel(wraps: false)

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        addSubview(button)
        addSubview(note)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    func show(_ header: ItemTableHeader, isFirst: Bool) {
        self.header = header
        self.isFirst = isFirst
        render()
    }

    /// What it last drew: each line's name, symbol and level, whether it was the first heading,
    /// and whether it was selected.
    private var drawn: [String]?

    override func build() -> Bool {
        let now =
            header.lines.map { "\($0.name)\u{1F}\($0.isSub)" } + [
                "\(isFirst)", "\(style.isEmphasized)", header.action?.title ?? "", header.note ?? "",
            ]
        button.show(header.action, color: style.secondary)
        guard now != drawn else { return false }
        drawn = now
        for line in lines { line.removeFromSuperview() }
        lines = header.lines.map { line in
            let font = RowStyle.label
            let label = RowLabel(wraps: false)
            label.show(line.name, font: font, color: line.isSub ? .secondaryLabelColor : .labelColor)
            addSubview(label)
            return label
        }
        note.isHidden = header.note == nil || header.action != nil
        note.show(header.note ?? "", font: RowStyle.figures, color: style.secondary)
        setAccessibilityLabel((header.lines.map(\.name) + [header.note].compactMap(\.self)).joined(separator: ", "))
        return true
    }

    @discardableResult override func place(width: CGFloat) -> CGFloat {
        let above = isFirst ? RowStyle.headingPadding : Spacing.wide
        let below = Spacing.tight
        let endWidth = !button.isHidden ? button.fittingSize.width : !note.isHidden ? note.naturalWidth : 0
        var y = above
        for (index, line) in lines.enumerated() {
            if index > 0 { y += Spacing.tight }
            let room = max(width - (index == 0 && endWidth > 0 ? endWidth + Spacing.small : 0), 0)
            let height = line.height(at: room + RowLabel.textInset)
            line.frame = NSRect(x: -RowLabel.textInset, y: y, width: room + RowLabel.textInset, height: height)
            y += height
        }
        if let first = lines.first {
            let baseline = first.frame.minY + first.firstBaselineOffsetFromTop
            if !button.isHidden { button.place(endingAt: width, baseline: baseline) }
            let end = min(first.naturalWidth - 2 * RowLabel.textInset, first.frame.maxX)
            note.frame = NSRect(
                x: end + Spacing.small - RowLabel.textInset, y: baseline - note.firstBaselineOffsetFromTop, width: note.naturalWidth,
                height: note.height(at: note.naturalWidth))
        }
        return ceil(y + below)
    }
}
