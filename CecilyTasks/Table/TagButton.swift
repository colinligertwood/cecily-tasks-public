import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The size of a row's tags, taken from a detail's button so every tag lines up with them.
enum TagMetrics {
    private static let sample = TagButton(symbol: "calendar", text: "Today", color: .secondaryLabelColor, help: nil, action: { _ in })
    private static let plainSample = TagButton(symbol: "calendar", text: "Today", color: .secondaryLabelColor, help: nil, action: nil)

    /// A tag's height.
    static let height: CGFloat = ceil(sample.intrinsicContentSize.height)
    /// Where a tag's words' baseline is, down from its top.
    static let baseline: CGFloat = sample.firstBaselineOffsetFromTop
    /// The room before a tag's symbol, inside its border. A button's cell places its image only
    /// once the button has its frame.
    static let inset: CGFloat = {
        sample.frame = NSRect(origin: .zero, size: sample.intrinsicContentSize)
        return floor(sample.cell?.imageRect(forBounds: sample.bounds).minX ?? 0)
    }()
    /// The width a border adds, which a tag without one is given room for too, so tags are spaced
    /// alike.
    static let borderWidth: CGFloat = ceil(sample.intrinsicContentSize.width - plainSample.intrinsicContentSize.width)
    /// How far a tag without a border is put along in its room so its symbol is where a bordered
    /// tag's is: a button without a border draws from its leading edge.
    static let plainOffset: CGFloat = {
        plainSample.frame = NSRect(origin: .zero, size: plainSample.intrinsicContentSize)
        return max(inset - floor(plainSample.cell?.imageRect(forBounds: plainSample.bounds).minX ?? 0), 0)
    }()
    /// The width of the column a tag's symbol is centred in, in a tile's grid: the widest of the
    /// details' own symbols.
    static let symbolColumn: CGFloat = ceil(
        ItemField.allCases.flatMap { [$0.symbol, $0.symbol(overdue: true)] }
            .compactMap { RowStyle.symbol($0, size: RowStyle.tagSymbolSize)?.size.width }.max() ?? 19)
    /// How far a tag in a tile's grid is put along in its room so its symbol column is where a
    /// bordered tag's with words is: one without a border, or a symbol alone, starts it sooner.
    static func columnOffset(bordered: Bool, alone: Bool) -> CGFloat {
        max(columnStarts[1][0] - columnStarts[bordered ? 1 : 0][alone ? 1 : 0], 0)
    }
    /// Where a tag's symbol column starts inside it, by whether it has a border, then by whether
    /// it's a symbol alone.
    private static let columnStarts: [[CGFloat]] = [false, true].map { bordered in
        [false, true].map { alone in
            let tag = TagButton(
                symbol: "calendar", text: alone ? nil : "Today", color: .secondaryLabelColor, help: nil, action: bordered ? { _ in } : nil)
            tag.symbolColumn = symbolColumn
            tag.frame = NSRect(origin: .zero, size: NSSize(width: tag.intrinsicContentSize.width, height: height))
            let image = tag.cell?.imageRect(forBounds: tag.bounds) ?? .zero
            return image.minX - (symbolColumn - image.width) / 2
        }
    }
    /// On a tile, the column the details' symbols hang in, centred under the circle, and as wide
    /// as puts their words where the title starts: no narrower than the widest symbol.
    static let hangingColumn: CGFloat = {
        let tag = TagButton(symbol: "calendar", text: "Today", color: .secondaryLabelColor, help: nil, action: nil)
        tag.symbolColumn = symbolColumn
        tag.frame = NSRect(origin: .zero, size: tag.fit())
        guard let cell = tag.cell as? TagButtonCell else { return symbolColumn }
        let column = cell.imageRect(forBounds: tag.bounds).midX + symbolColumn / 2
        let gap = cell.wordsStart(forBounds: tag.bounds) - column
        return max(symbolColumn, floor(2 * (RowStyle.textLeading - RowStyle.markWidth / 2 - gap)))
    }()

    /// Between a tag's symbol and its words: a space at the tags' size.
    static let wordGap = ceil((" " as NSString).size(withAttributes: [.font: RowStyle.figures]).width)
    /// Between one tag's words and the next tag's symbol in a group, as several contexts are, so a
    /// group reads as one.
    static let tagGap = Spacing.tight
    /// Between one group of tags and the next, under the room between rows, so a line of tags
    /// reads as one.
    static let groupGap = Spacing.small

    /// Lays `groups` of tags out on one line, `room` wide from `left`, on a line of details whose
    /// top is `top`, by what they draw rather than their frames: `tagGap` between one tag's words
    /// and the next's symbol in a group, and `groupGap` between groups. A group that doesn't fit is
    /// hidden, and one that does is shown.
    static func place(_ groups: [[NSView]], left: CGFloat, top: CGFloat, room: CGFloat) {
        let y = top + RowStyle.detail.ascender - baseline
        let ink = { (view: NSView) -> CGFloat in (view as? TagButton)?.ink.width ?? 0 }
        var x = left
        for group in groups {
            let groupWidth = group.map(ink).reduce(0, +) + CGFloat(max(group.count - 1, 0)) * tagGap
            let before = x > left ? groupGap : 0
            guard x + before + groupWidth <= left + room else {
                for view in group { view.isHidden = true }
                continue
            }
            x += before
            for (index, view) in group.enumerated() {
                guard let tag = view as? TagButton else { continue }
                tag.isHidden = false
                if index > 0 { x += tagGap }
                let size = tag.fit()
                tag.frame = NSRect(x: x - tag.ink.lead, y: y, width: size.width, height: size.height)
                x += tag.ink.width
            }
        }
    }
}

/// A row's tag: a symbol, in outline, with its text after it unless it's a symbol alone, or its
/// text alone, small and grey, the symbol in the colour it's given, when it's given one. With an
/// action it's a button that opens its detail, given the tag, with a capsule border while the
/// pointer is over it; without one it only shows something, unchanged by the pointer, and a click
/// on it is the row's.
final class TagButton: NSButton {
    override class var cellClass: AnyClass? {
        get { TagButtonCell.self }
        set {}
    }

    private let opens: ((TagButton) -> Void)?
    /// The detail it shows, when it shows one.
    var field: ItemField?

    /// The width of a column its symbol is centred in, its words starting after it, so tags line
    /// up; nil for its symbol and words side by side.
    var symbolColumn: CGFloat? {
        get { (cell as? TagButtonCell)?.symbolColumn }
        set {
            guard let cell = cell as? TagButtonCell, cell.symbolColumn != newValue else { return }
            cell.symbolColumn = newValue
            invalidateIntrinsicContentSize()
        }
    }
    /// Its words in full, which it shows unless they're cut short to fit.
    private var words = NSAttributedString()

    /// `symbolColor`, when it's given, is the symbol's colour: a state's, or the words' on a
    /// selected row. The symbol is drawn in outline unless `keepsFill`.
    init(
        symbol: String?, text: String?, color: NSColor, symbolColor: NSColor? = nil, keepsFill: Bool = false, help: String?,
        action: ((TagButton) -> Void)?
    ) {
        opens = action
        super.init(frame: .zero)
        bezelStyle = .accessoryBar
        borderShape = .capsule
        isBordered = action != nil
        showsBorderOnlyWhileMouseInside = action != nil
        controlSize = .mini
        refusesFirstResponder = true
        imagePosition = symbol == nil ? .noImage : text == nil ? .imageOnly : .imageLeading
        imageHugsTitle = true
        // A symbol given a colour is drawn in it, at the same size; one without takes the button's
        // own grey.
        let size = NSImage.SymbolConfiguration(pointSize: RowStyle.tagSymbolSize, weight: .regular)
        let configuration = symbolColor.map { size.applying(.init(paletteColors: [$0])) } ?? size
        self.image = symbol.flatMap {
            NSImage(systemSymbolName: keepsFill ? $0 : RowStyle.outline(of: $0), accessibilityDescription: nil)?.withSymbolConfiguration(
                configuration)
        }
        words = NSAttributedString(string: text ?? "", attributes: [.font: RowStyle.figures, .foregroundColor: color])
        attributedTitle = words
        toolTip = help
        if action != nil {
            target = self
            self.action = #selector(open)
        } else {
            setAccessibilityRole(.staticText)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    @objc private func open() { opens?(self) }

    /// A tag without an action takes no clicks, so they go to its row.
    override func hitTest(_ point: NSPoint) -> NSView? {
        opens == nil ? nil : super.hitTest(point)
    }

    /// Its size: the button's own, as wide as it would be with a border, at a tag's height.
    func fit() -> NSSize {
        let width = intrinsicContentSize.width + (isBordered ? 0 : TagMetrics.borderWidth)
        return NSSize(width: ceil(width), height: TagMetrics.height)
    }

    /// Its size no wider than `width`: its words in full when they fit, or else cut short with an
    /// ellipsis, as few cut as fit, whole in its help tag, keeping three letters at least; nil
    /// when it doesn't fit.
    func fit(within width: CGFloat) -> NSSize? {
        if attributedTitle != words { attributedTitle = words }
        let full = fit()
        guard full.width > width else { return full }
        let text = words.string
        guard text.count > 3 else { return nil }
        let attributes = words.attributes(at: 0, effectiveRange: nil)
        let cut = { (count: Int) in
            NSAttributedString(string: text.prefix(count).trimmingCharacters(in: .whitespaces) + "…", attributes: attributes)
        }
        // The longest cut that fits, found by halving the letters it could keep.
        var fitting: (title: NSAttributedString, size: NSSize)?
        var (fewest, most) = (3, text.count - 1)
        while fewest <= most {
            let count = (fewest + most) / 2
            attributedTitle = cut(count)
            let size = fit()
            if size.width <= width {
                fitting = (attributedTitle, size)
                fewest = count + 1
            } else {
                most = count - 1
            }
        }
        guard let fitting else {
            attributedTitle = words
            return nil
        }
        attributedTitle = fitting.title
        if toolTip == nil { toolTip = text }
        return fitting.size
    }

    /// Where what it draws starts inside it, at its own size, and how wide it is: its symbol, and
    /// its words `TagMetrics.wordGap` after it.
    var ink: (lead: CGFloat, width: CGFloat) {
        let bounds = NSRect(origin: .zero, size: fit())
        let words = attributedTitle.length > 0 ? ceil(attributedTitle.size().width) : 0
        guard image != nil, let cell else {
            // Words alone are drawn centred in the title's rect.
            return ((cell?.titleRect(forBounds: bounds).midX ?? words / 2) - words / 2, words)
        }
        let symbol = cell.imageRect(forBounds: bounds)
        return (symbol.minX, symbol.width + (words > 0 ? TagMetrics.wordGap + words : 0))
    }

    /// Puts it in `slot`, a tag's room, with its symbol where a bordered tag's is.
    func place(in slot: NSRect) {
        let offset =
            symbolColumn != nil
            ? TagMetrics.columnOffset(bordered: isBordered, alone: imagePosition == .imageOnly) : isBordered ? 0 : TagMetrics.plainOffset
        frame = NSRect(x: slot.minX + offset, y: slot.minY, width: max(slot.width - offset, 0), height: slot.height)
    }
}

/// A tag's cell: with a symbol column, its symbol centred in the column where its symbol would
/// start, and its words after the column, as far from it as from the symbol otherwise; without
/// one, its words `TagMetrics.wordGap` after its symbol, a space's width.
final class TagButtonCell: NSButtonCell {
    var symbolColumn: CGFloat?

    /// How much nearer its symbol its words are than the button would put them.
    private var closing: CGFloat {
        guard symbolColumn == nil, image != nil, attributedTitle.length > 0 else { return 0 }
        let natural = natural(in: NSRect(x: 0, y: 0, width: 100, height: 20))
        return max(natural.title.minX - natural.image.maxX - TagMetrics.wordGap, 0)
    }

    /// Where the symbol and words go side by side in `rect`, at the cell's own width.
    private func natural(in rect: NSRect) -> (image: NSRect, title: NSRect) {
        let bounds = NSRect(x: rect.minX, y: rect.minY, width: super.cellSize.width, height: rect.height)
        return (super.imageRect(forBounds: bounds), super.titleRect(forBounds: bounds))
    }

    /// How much wider the column is than the symbol.
    private var widening: CGFloat {
        symbolColumn.map { max($0 - (image?.size.width ?? 0), 0) } ?? 0
    }

    override var cellSize: NSSize {
        var size = super.cellSize
        size.width += widening - closing
        return size
    }

    override func imageRect(forBounds rect: NSRect) -> NSRect {
        guard let symbolColumn else { return super.imageRect(forBounds: rect) }
        let image = natural(in: rect).image
        return NSRect(x: image.minX + (symbolColumn - image.width) / 2, y: image.minY, width: image.width, height: image.height)
    }

    /// Where its words start in `rect`, with a symbol column, as it draws them.
    func wordsStart(forBounds rect: NSRect) -> CGFloat {
        natural(in: rect).title.minX + widening
    }

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        guard symbolColumn != nil else {
            var moved = frame
            moved.origin.x -= closing
            return super.drawTitle(title, withFrame: moved, in: controlView)
        }
        var moved = frame
        moved.origin.x = natural(in: controlView.bounds).title.minX + widening
        return super.drawTitle(title, withFrame: moved, in: controlView)
    }
}
