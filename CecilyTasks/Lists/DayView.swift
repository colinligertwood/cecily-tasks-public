import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A day's calendar events to scale, as Calendar draws a day: a line across at each hour, named at
/// its start, and each event a block as tall as it's long, with those that overlap lying over one
/// another. The all-day events are in rows above the hours. Today has a line at now, while it's within the
/// hours, which moves by the minute and stops at an event's block, with its time when the hours' names leave room for it. Events
/// that are over are faded.
///
/// The hours fill the view's height but for a margin, every one as tall as the next and at least
/// `leastHour`.
final class DayView: EventBlocksView {
    /// What it shows: the events on `day`.
    struct Day {
        let day: LocalDate
        let isToday: Bool
        let events: [CalendarEvent]
    }

    private var shown: Day?
    private let nowDot = NowDot()
    private var timer: Timer?
    /// The hours as last laid out, and how tall one is.
    private var hours = DayLayout.usualHours
    private var hourHeight = DayView.leastHour
    /// Where now is in the hours, while it's shown.
    private var nowHour: Double?
    /// Where the hours' lines start, after their names.
    private var gutter: CGFloat = 0
    /// Where the events are among the hours.
    private var track = NSRect.zero

    /// The shortest an hour is: an event an hour long has room for its name.
    private static let leastHour = leastBlock + Spacing.tight
    /// The shortest a block is, with the gap after it: a line of its name, and its badge.
    private static let leastBlock = RowStyle.labelLine + Spacing.tight + 1
    /// How tall a short event's block is when nothing starts just after it: a line of its name with
    /// room around it and its badge.
    private static let roomyBlock = RowStyle.labelLine + 2 * Spacing.tight + Spacing.hairline
    /// How much further in an event is than one it lies over.
    private static let overlapIndent = Spacing.large
    private static let allDayHeight = RowStyle.labelLine + 2 * Spacing.tight
    /// Between the last hour's line and the view's bottom edge.
    private static let bottomMargin = Spacing.wide

    isolated deinit {
        timer?.invalidate()
    }

    func show(_ day: Day) {
        shown = day
        arrange()
        waitForNextMinute()
    }

    /// With every hour at its shortest.
    override var leastHeight: CGFloat {
        guard let shown else { return 0 }
        let hours = DayLayout.hours(of: shown.events, on: shown.day, in: .current)
        return Self.trackTop(allDay: shown.events.count { $0.fills(shown.day, in: .current) }) + CGFloat(hours.count - 1) * Self.leastHour
            + Self.bottomMargin
    }

    /// Where the hours start: under the all-day events, or with none, with room for the first hour's
    /// name.
    private static func trackTop(allDay count: Int) -> CGFloat {
        guard count > 0 else { return ceil(topMargin + RowStyle.labelLine / 2) }
        return ceil(topMargin + CGFloat(count) * (allDayHeight + Spacing.hairline) + Spacing.medium)
    }

    // MARK: Now

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        waitForNextMinute()
    }

    /// Arranges the day again as the next minute starts, while it's today and in a window.
    private func waitForNextMinute() {
        timer?.invalidate()
        timer = nil
        guard window != nil, shown?.isToday == true else { return }
        let next = Calendar.current.nextDate(after: .now, matching: DateComponents(second: 0), matchingPolicy: .nextTime)
        timer = Timer.scheduledTimer(withTimeInterval: max(next?.timeIntervalSinceNow ?? 60, 1), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.arrange()
                self?.waitForNextMinute()
            }
        }
    }

    // MARK: Layout

    /// Puts the hours, the events and the line at now where they go at the view's size.
    override func arrange() {
        guard let shown, bounds.width > 0, bounds.height > 0 else { return }
        let calendar = Calendar.current
        let now = Date.now
        hours = DayLayout.hours(of: shown.events, on: shown.day, in: calendar)
        gutter = Self.gutter(for: hours)
        let top = Self.trackTop(allDay: shown.events.count { $0.fills(shown.day, in: calendar) })
        let count = CGFloat(hours.count - 1)
        hourHeight = max((bounds.height - top - Self.bottomMargin) / count, Self.leastHour)
        track = NSRect(
            x: gutter + Spacing.hairline, y: top, width: bounds.width - gutter - 2 * Spacing.hairline,
            height: (count * hourHeight).rounded())
        let layout = DayLayout(
            shown.events, on: shown.day, hours: hours, now: shown.isToday ? now : nil, least: Double(Self.leastBlock / hourHeight),
            roomy: Double(Self.roomyBlock / hourHeight),
            indent: Double(Self.overlapIndent / track.width), in: calendar)

        show(allDayPlaces(layout.allDay) + timedPlaces(layout.blocks), and: [nowDot])

        nowHour = layout.now
        nowDot.isHidden = layout.now == nil
        if let hour = layout.now {
            nowDot.frame = NSRect(
                x: gutter - NowDot.size / 2, y: (y(at: hour) - NowDot.size / 2).rounded(), width: NowDot.size, height: NowDot.size)
        }
        needsDisplay = true
    }

    private func y(at hour: Double) -> CGFloat { track.minY + CGFloat(hour - Double(hours.lowerBound)) * hourHeight }

    /// The timed events' places, each cut away where a later one lies over it.
    private func timedPlaces(_ blocks: [DayLayout.Block]) -> [Place] {
        let frames = blocks.map { block in
            let (top, bottom) = (y(at: block.start).rounded(), y(at: block.end).rounded())
            let left = (track.minX + CGFloat(block.left) * track.width).rounded()
            return NSRect(x: left, y: top + 1, width: track.maxX - left, height: bottom - top - Spacing.hairline)
        }
        return zip(blocks, frames).enumerated().map { index, row in
            let (block, frame) = row
            let over = frames.dropFirst(index + 1).filter { $0.intersects(frame) }.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
            return Place(event: block.event, frame: frame, over: over)
        }
    }

    /// The all-day events' places, a row each.
    private func allDayPlaces(_ events: [CalendarEvent]) -> [Place] {
        events.enumerated().map { index, event in
            let top = Self.topMargin + CGFloat(index) * (Self.allDayHeight + Spacing.hairline)
            return Place(event: event, frame: NSRect(x: track.minX, y: top.rounded(), width: track.width, height: Self.allDayHeight))
        }
    }

    /// An all-day event isn't where the day starts.
    override func isFirstToSelect(_ event: CalendarEvent) -> Bool {
        super.isFirstToSelect(event) && shown.map { !event.fills($0.day, in: .current) } ?? true
    }

    override func reveal(_ event: CalendarEvent) {
        guard let block = blocks.first(where: { $0.event.selectionID == event.selectionID }) else { return }
        scrollToVisible(block.frame.insetBy(dx: 0, dy: -Spacing.small))
    }

    // MARK: Drawing

    /// An hour's name, "9 AM", or "Noon" where the clock has mornings and afternoons, and "9" or
    /// "09" where it doesn't.
    private static func name(of hour: Int) -> String {
        let date = LocalDate(2026, 1, 1).date(in: .current, hour: hour % 24)
        let name = date.formatted(Date.FormatStyle().hour(.defaultDigits(amPM: .abbreviated)))
        return hour == 12 && name != date.formatted(Date.FormatStyle().hour(.defaultDigits(amPM: .omitted))) ? "Noon" : name
    }

    private static func size(of name: String) -> NSSize { (name as NSString).size(withAttributes: [.font: RowStyle.figures]) }

    private static let timeFont = NSFont.figures(.label)

    /// The width of the hours' names and the space after them.
    private static func gutter(for hours: ClosedRange<Int>) -> CGFloat {
        ceil(hours.map { size(of: name(of: $0)).width }.max() ?? 0) + Spacing.small
    }

    /// Draws `name` before the hours' lines, centred on `middle`.
    private func draw(_ name: String, at middle: CGFloat, font: NSFont = RowStyle.figures, color: NSColor = .secondaryLabelColor) {
        let words = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: color])
        let size = words.size()
        words.draw(at: NSPoint(x: gutter - Spacing.small - size.width, y: middle - size.height / 2))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard shown != nil else { return }
        let nowY = nowHour.map(y)
        let time = Date.now.formatted(Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute())
        // The time at now is there when the hours' names are wide enough to have room for it.
        let hasRoom = (time as NSString).size(withAttributes: [.font: Self.timeFont]).width <= gutter - Spacing.small
        let timeY = hasRoom ? nowY : nil
        for hour in hours {
            let middle = y(at: Double(hour))
            // The time at now takes the place of an hour's name it would touch.
            if let timeY, abs(timeY - middle) < RowStyle.detailLine { continue }
            draw(Self.name(of: hour), at: middle)
        }
        if let timeY { draw(time, at: timeY, font: Self.timeFont, color: .labelColor) }

        NSGraphicsContext.saveGraphicsState()
        for block in blocks { DayBlock.clip(around: block.frame, in: bounds) }
        NSColor.separatorColor.setFill()
        for hour in hours {
            NSRect(x: gutter, y: y(at: Double(hour)).rounded(), width: bounds.width - gutter, height: 1).fill()
        }
        if nowHour != nil {
            NSColor.labelColor.setFill()
            NSRect(x: gutter, y: nowDot.frame.midY - 0.5, width: bounds.width - gutter, height: 1).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// The dot at the start of the line at now, over the edge of a block that's there. Clicks go through
/// it.
private final class NowDot: NSView {
    static let size: CGFloat = 7

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
