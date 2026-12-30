import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A calendar event's row: a dot in its calendar's colour and its title, struck through and grey
/// when it's cancelled. On two lines, when it starts and ends, with the day, and the name of its
/// room are under its title, as tags. On one, given as `line`, its time is before its title, in a
/// column, and after it are its room and how many things there are to raise at its meeting. When they don't
/// all fit, the room goes, then the title is cut short.
final class EventRowCell: TableRowCell {
    static let identifier = NSUserInterfaceItemIdentifier("EventRowCell")

    private var event: CalendarEvent?
    private var line: EventLine?

    private let dot = NSImageView()
    private let time = RowLabel(wraps: false)
    private let title = RowLabel(wraps: false)
    private var when: TagButton?
    private var room: TagButton?
    private var toRaise: TagButton?
    private var tags: [TagButton] { [when, room, toRaise].compactMap(\.self) }

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        for view in [dot, time, title] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// How wide the column of `times` is: the widest of them.
    static func width(ofTimes times: [String]) -> CGFloat {
        times.map { ceil(($0 as NSString).size(withAttributes: [.font: RowStyle.figures]).width) }.max() ?? 0
    }

    func show(_ event: CalendarEvent, line: EventLine?) {
        self.event = event
        self.line = line
        render()
    }

    override func build() -> Bool {
        guard let event else { return false }
        let style = style
        dot.image = RowStyle.symbol("circle.fill", size: NSFont.text(.detail).pointSize)
        let calendarColor = CalendarFeed.shared.color(of: event.calendarID).map { NSColor($0) }
        dot.contentTintColor =
            style.isEmphasized ? style.primary : calendarColor ?? style.secondary
        let words = style.secondary
        title.show(
            event.displayTitle, font: RowStyle.title, color: event.isCancelled ? style.secondary : style.primary,
            struck: event.isCancelled)
        time.isHidden = line == nil
        time.show(line?.time ?? "", font: RowStyle.figures, color: words)
        time.toolTip = event.fullWhen
        for tag in tags { tag.removeFromSuperview() }
        when =
            line == nil ? TagButton(symbol: nil, text: event.when(showsDay: true), color: words, help: event.fullWhen, action: nil) : nil
        room = CalendarFeed.shared.room(of: event).map { TagButton(symbol: nil, text: $0, color: words, help: nil, action: nil) }
        toRaise = line.flatMap { line in
            line.toRaise > 0
                ? TagButton(symbol: "text.bubble", text: "\(line.toRaise.formatted()) to raise", color: words, help: nil, action: nil) : nil
        }
        for tag in tags { addSubview(tag) }
        setAccessibilityLabel([line?.time, event.displayTitle].compactMap(\.self).joined(separator: ", "))
        return true
    }

    @discardableResult override func place(width: CGFloat) -> CGFloat {
        guard event != nil else { return 0 }
        let layout = (line == nil ? RowForm.titleDetails : .title).layout(nested: false)
        let dotSize = dot.image?.size ?? NSSize(width: Spacing.small, height: Spacing.small)
        dot.frame = NSRect(
            x: (RowStyle.markWidth - dotSize.width) / 2, y: layout.title + (RowStyle.titleLine - dotSize.height) / 2, width: dotSize.width,
            height: dotSize.height)
        if let line {
            place(line, top: layout.title, width: width)
        } else {
            let left = RowStyle.textLeading
            let contentWidth = max(width - left, RowStyle.leastTextWidth)
            place(title, font: RowStyle.title, left: left, top: layout.title, width: contentWidth)
            TagMetrics.place(tags.map { [$0] }, left: left, top: layout.details ?? layout.title + RowStyle.titleLine, room: contentWidth)
        }
        return layout.height
    }

    /// Lays out the row's one line, its title's line starting at `top`, everything on the title's
    /// baseline.
    private func place(_ line: EventLine, top: CGFloat, width: CGFloat) {
        let baseline = top + RowStyle.title.ascender
        let detailTop = baseline - RowStyle.detail.ascender
        place(time, font: RowStyle.figures, left: RowStyle.textLeading, top: detailTop, width: line.timeWidth)
        let left = RowStyle.textLeading + line.timeWidth + Spacing.small
        let space = max(width - left, RowStyle.leastTextWidth)
        let room = { (tag: TagButton?) in tag.map { $0.ink.width + TagMetrics.groupGap } ?? 0 }
        let words = title.naturalWidth
        let showsRoom = words + room(self.room) + room(toRaise) <= space
        self.room?.isHidden = !showsRoom
        let titleWidth = min(words, max(space - (showsRoom ? room(self.room) : 0) - room(toRaise), RowStyle.leastTextWidth))
        place(title, font: RowStyle.title, left: left, top: top, width: titleWidth)
        let after = left + titleWidth + TagMetrics.groupGap
        let shown = [showsRoom ? self.room : nil, toRaise].compactMap(\.self)
        TagMetrics.place(shown.map { [$0] }, left: after, top: detailTop, room: max(width - after, 0))
    }

    /// Puts `label`, in `font`, with its text starting at `left` on a line whose top is `top`.
    private func place(_ label: RowLabel, font: NSFont, left: CGFloat, top: CGFloat, width: CGFloat) {
        label.frame = NSRect(
            x: left - RowLabel.textInset, y: top + font.ascender - label.firstBaselineOffsetFromTop, width: width + 2 * RowLabel.textInset,
            height: label.height(at: width + 2 * RowLabel.textInset))
    }
}

/// A day's name among a stop's events, over that day's: the details' size, semibold, in the text's
/// colour, where the events' titles start, 16 points below the event before and 2 above its own.
final class DayLineCell: TableRowCell {
    static let identifier = NSUserInterfaceItemIdentifier("DayLineCell")

    private let label = RowLabel(wraps: false)
    private var name = ""

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    func show(_ name: String) {
        self.name = name
        render()
    }

    override func build() -> Bool {
        label.show(name, font: RowStyle.label, color: style.primary)
        setAccessibilityLabel(name)
        setAccessibilityRole(.staticText)
        return true
    }

    @discardableResult override func place(width: CGFloat) -> CGFloat {
        let labelWidth = max(width - RowStyle.textLeading, RowStyle.leastTextWidth)
        label.frame = NSRect(
            x: RowStyle.textLeading - RowLabel.textInset, y: Spacing.large + RowStyle.label.ascender - label.firstBaselineOffsetFromTop,
            width: labelWidth + RowLabel.textInset, height: label.height(at: labelWidth + RowLabel.textInset))
        return ceil(Spacing.large + RowStyle.labelLine + RowStyle.detailsGap)
    }
}
