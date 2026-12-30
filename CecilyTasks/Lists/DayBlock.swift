import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// An event's block (`EventBlocksView`), as Calendar draws one: a wash of its calendar's colour
/// with a bar of it at its start, and in a darker shade of it, or a lighter one in Dark Mode, its
/// name and under that its details: its start, when the block says one, and its room. At the end of
/// the name's line is a badge, a speech bubble holding how many things there are to raise at its
/// meeting, which the words make room for. Selected, it's filled with the colour, dark enough for
/// its words to read in white. The name takes a second line when there's height for it. One too short for two lines has
/// its name, and its details if they fit, on one. Where a later block lies over it, it's cut away
/// with a thin gap around the other, and its words keep to what's left clear. One that's over is
/// faded, its words grey, and a cancelled one is struck through too. Its help tag has what there
/// isn't room for.
final class DayBlock: NSView, NSMenuDelegate {
    private(set) var event: CalendarEvent
    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            needsDisplay = true
            setAccessibilitySelected(isSelected)
        }
    }

    private var name = ""
    /// Its start, when it says one, and its room.
    private var details: String?
    /// How many things there are to raise at its meeting.
    private var toRaise = 0
    /// Its calendar's colour, or grey for one without a colour.
    private var color = NSColor.systemGray
    /// Whether it's over or cancelled.
    private var isFaded = false
    private var isStruck = false
    /// The later blocks that lie over this one, in its own coordinates.
    private var over: [NSRect] = []
    /// Whether rows that can be dropped on it are over it, and whether its menu is open; each
    /// outlines it.
    private var isTargeted = false { didSet { if isTargeted != oldValue { needsDisplay = true } } }
    private var isMenuOpen = false { didSet { if isMenuOpen != oldValue { needsDisplay = true } } }

    /// How wide the bar at its start is, and how far in from the block's edges.
    private static let bar: CGFloat = 3
    private static let barInset: CGFloat = 3
    private static let wordsLeft = Spacing.medium
    private static let radius: CGFloat = 5

    private var day: EventBlocksView? { superview as? EventBlocksView }

    init(_ event: CalendarEvent) {
        self.event = event
        super.init(frame: .zero)
        registerForDraggedTypes([ItemsDrag.pasteboardType])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Open") { [weak self] in
                guard let self, let day else { return false }
                day.actions.open([event.selectionID])
                return true
            }
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// Shows the event at `place`, with how many things there are to raise at its meeting.
    func show(_ place: EventBlocksView.Place, isPast: Bool, toRaise: Int) {
        event = place.event
        self.toRaise = toRaise
        over = place.over
        name = event.displayTitle
        let room = CalendarFeed.shared.room(of: event)
        let details = [place.time, room].compactMap(\.self)
        self.details = details.isEmpty ? nil : details.joined(separator: ", ")
        isStruck = event.isCancelled
        isFaded = isPast || isStruck
        color = CalendarFeed.shared.color(of: event.calendarID).map { NSColor($0) } ?? .systemGray
        let help = [name, event.fullWhen] + [room, toRaise > 0 ? "\(toRaise.formatted()) to raise" : nil].compactMap(\.self)
        let tip = help.joined(separator: "\n")
        if toolTip != tip { toolTip = tip }
        setAccessibilityLabel((help + (isPast ? ["over"] : [])).joined(separator: ", "))
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    // MARK: Clicks and menus

    override func mouseDown(with event: NSEvent) {
        day?.clicked(self.event.selectionID, with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    private func contextMenu() -> NSMenu? {
        guard let day else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        RowMenuItem.fill(menu, with: day.menuItems(for: event.selectionID))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) { isMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) { isMenuOpen = false }

    override func accessibilityPerformPress() -> Bool {
        guard let day else { return false }
        day.window?.makeFirstResponder(day)
        day.select([event.selectionID])
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = contextMenu() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + Spacing.hairline), in: self)
        return true
    }

    // MARK: Drops

    /// Rows can be raised at an event that its calendar identifies.
    private func takes(_ info: NSDraggingInfo) -> Bool {
        !event.seriesID.isEmpty && !ItemsDrag.read(from: info.draggingPasteboard).isEmpty
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isTargeted = takes(sender)
        return isTargeted ? .link : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { isTargeted ? .link : [] }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { isTargeted = false }

    override func draggingEnded(_ sender: any NSDraggingInfo) { isTargeted = false }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let day, takes(sender) else { return false }
        return day.drop(ItemsDrag.read(from: sender.draggingPasteboard), event)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        for block in over { Self.clip(around: block.insetBy(dx: -Spacing.hairline, dy: -Spacing.hairline), in: bounds) }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius)
        shape.addClip()
        fill.setFill()
        bounds.fill()
        (isSelected ? NSColor.white.withAlphaComponent(0.7) : isFaded ? color.withAlphaComponent(0.45) : color).setFill()
        let bar = NSRect(x: Self.barInset, y: Self.barInset, width: Self.bar, height: bounds.height - 2 * Self.barInset)
        NSBezierPath(roundedRect: bar, xRadius: Self.bar / 2, yRadius: Self.bar / 2).fill()
        if isTargeted || isMenuOpen {
            if isTargeted {
                DropLook.fill.setFill()
                bounds.fill(using: .sourceOver)
            }
            DropLook.outline.setStroke()
            // Half of the line is outside the shape, and clipped.
            shape.lineWidth = 2 * DropLook.outlineWidth
            shape.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        drawWords()
    }

    /// Keeps what's drawn in `bounds` out of a block's shape at `frame`.
    static func clip(around frame: NSRect, in bounds: NSRect) {
        let outside = NSBezierPath(rect: bounds.union(frame))
        outside.append(NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius))
        outside.windingRule = .evenOdd
        outside.addClip()
    }

    private var fill: NSColor {
        if isSelected { return Self.selected(color) }
        return color.withAlphaComponent(isFaded ? 0.1 : 0.22)
    }

    /// The colour of its words: its calendar's, far enough towards black, or white in Dark Mode, to
    /// read on the wash of it.
    private var ink: NSColor {
        if isSelected { return .white }
        if isFaded { return .secondaryLabelColor }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return Self.shade(color, by: isDark ? 0.5 : 0.45, with: isDark ? .white : .black)
    }

    /// `color` darkened, by a fifth and then as far as it takes for white words on it to have a
    /// contrast of 4.5 to 1.
    static func selected(_ color: NSColor) -> NSColor {
        var fraction: CGFloat = 0.2
        while fraction < 1, contrastWithWhite(of: shade(color, by: fraction, with: .black)) < 4.5 { fraction += 0.05 }
        return shade(color, by: fraction, with: .black)
    }

    /// The contrast ratio between white and `color`, from 1 to 21, by their relative luminance.
    static func contrastWithWhite(of color: NSColor) -> CGFloat {
        guard let color = color.usingColorSpace(.sRGB) else { return 1 }
        let linear = { (part: CGFloat) in part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
        return 1.05 / (luminance + 0.05)
    }

    private static func shade(_ color: NSColor, by fraction: CGFloat, with other: NSColor) -> NSColor {
        color.usingColorSpace(.sRGB)?.blended(withFraction: fraction, of: other) ?? color
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// The part of the block its words have: beside the blocks over it that start by its name, and
    /// above those that start further down.
    private var clear: NSSize {
        let beside = over.filter { $0.minY < RowStyle.labelLine }.map(\.minX).min().map { $0 - Spacing.hairline } ?? bounds.width
        let above = over.filter { $0.minY >= RowStyle.labelLine && $0.minX < beside }.map(\.minY).min() ?? bounds.height
        return NSSize(width: beside, height: above)
    }

    private func drawWords() {
        let clear = clear
        let ink = ink
        let left = Self.wordsLeft
        let width = max(clear.width - left - Spacing.tight, 0)
        let (line, detailLine) = (RowStyle.labelLine, RowStyle.detailLine)
        var nameLook: [NSAttributedString.Key: Any] = [.font: RowStyle.label, .foregroundColor: ink]
        if isStruck { nameLook[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let name = NSAttributedString(string: name, attributes: nameLook)
        let detail = { (words: String) in NSAttributedString(string: words, attributes: [.font: RowStyle.figures, .foregroundColor: ink]) }

        // The badge is always whole: at the end of the name's line, or where that would leave the
        // name next to nothing, on the line under it.
        let badge = toRaise > 0 ? badgeWidth + Spacing.tight : 0
        let hasTwoLines = clear.height >= line + detailLine
        let isBadgeBelow = hasTwoLines && width - badge < min(Self.width(of: name), Spacing.wide)
        let nameWidth = isBadgeBelow ? width : width - badge

        guard hasTwoLines, details != nil || isBadgeBelow else {
            let words = NSMutableAttributedString(attributedString: name)
            if let details { words.append(detail("  " + details)) }
            let fits = Self.width(of: words) <= nameWidth
            let lines: CGFloat = !fits && clear.height >= 2 * line ? 2 : 1
            let top = min((clear.height - line * lines) / 2, Spacing.small)
            draw(fits ? words : name, at: NSPoint(x: left, y: top), width: nameWidth, lines: lines)
            drawBadge(endingAt: left + width, top: top)
            return
        }

        let gap = min(RowStyle.detailsGap, clear.height - line - detailLine)
        let spare = clear.height - line - gap - detailLine
        let lines: CGFloat = spare >= line && Self.width(of: name) > nameWidth ? 2 : 1
        let top = min((spare - line * (lines - 1)) / 2, Spacing.small)
        let under = top + line * lines + gap
        draw(name, at: NSPoint(x: left, y: top), width: nameWidth, lines: lines)
        if let details { draw(detail(details), at: NSPoint(x: left, y: under), width: isBadgeBelow ? width - badge : width) }
        drawBadge(endingAt: left + width, top: isBadgeBelow ? under : top)
    }

    private static func width(of words: NSAttributedString) -> CGFloat { ceil(words.size().width) }

    /// The narrowest words are drawn: about a letter and the ellipsis after it.
    private static let leastWords = Spacing.large

    /// Draws `words` from `point`, on as many as `lines` lines, the last cut short when they don't
    /// fit; nothing in less than `leastWords`.
    private func draw(_ words: NSAttributedString, at point: NSPoint, width: CGFloat, lines: CGFloat = 1) {
        guard width >= Self.leastWords else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = lines > 1 ? .byWordWrapping : .byTruncatingTail
        let text = NSMutableAttributedString(attributedString: words)
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        text.draw(
            with: NSRect(origin: point, size: NSSize(width: width, height: ceil(lines * RowStyle.labelLine) + 1)),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private static let badgeFont = NSFont.figures(.label)
    /// How tall the badge's bubble is, and the tail under it, which fit in the shortest block.
    private static let badgeHeight: CGFloat = 12
    private static let badgeTail: CGFloat = 2

    private var badgeWidth: CGFloat {
        max(Self.badgeHeight + 3, Self.width(of: badgeCount(.labelColor)) + Spacing.small)
    }

    private func badgeCount(_ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: toRaise.formatted(), attributes: [.font: Self.badgeFont, .foregroundColor: color])
    }

    /// Draws the badge, a filled speech bubble holding how many things there are to raise, centred
    /// on the capitals of a line of the name that starts at `top`, or higher where its tail would
    /// reach the block's bottom edge.
    private func drawBadge(endingAt right: CGFloat, top: CGFloat) {
        guard toRaise > 0 else { return }
        let lowest = bounds.height - 1 - Self.badgeTail - Self.badgeHeight / 2
        let middle = min(top + RowStyle.label.ascender - RowStyle.label.capHeight / 2, lowest)
        let body = NSRect(x: right - badgeWidth, y: middle - Self.badgeHeight / 2, width: badgeWidth, height: Self.badgeHeight)
        ink.setFill()
        NSBezierPath(roundedRect: body, xRadius: body.height / 2, yRadius: body.height / 2).fill()
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: body.minX + 3, y: body.maxY - 4))
        tail.line(to: NSPoint(x: body.minX + 2, y: body.maxY + Self.badgeTail))
        tail.line(to: NSPoint(x: body.minX + 8, y: body.maxY - 1))
        tail.close()
        tail.fill()
        let count = badgeCount(isSelected ? fill : .textBackgroundColor)
        let baseline = middle + Self.badgeFont.capHeight / 2
        count.draw(at: NSPoint(x: body.midX - count.size().width / 2, y: baseline - Self.badgeFont.ascender))
    }
}
