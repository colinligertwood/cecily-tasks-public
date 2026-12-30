import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// Several days' calendar events in a list: each a block of the same height, with its
/// name over its start and its room, under the name of the day it's on. With no events
/// at all, it says so.
///
/// It's in a scroll view, which tells it when it has scrolled (`scrolled()`). Only the blocks and names
/// in sight, or near it, are there.
final class EventListView: EventBlocksView {
    /// A day, and its events.
    struct Day: Equatable {
        let day: LocalDate
        let events: [CalendarEvent]
    }

    private var days: [Day] = []
    private var places: [Place] = []
    /// The days' names, and the line saying there are no events, and where each starts.
    private var names: [(name: String, isNote: Bool, top: CGFloat)] = []
    private var labels: [String: NSTextField] = [:]
    /// The part of the list whose blocks are there.
    private var filled: ClosedRange<CGFloat>?

    private static let blockHeight = ceil(RowStyle.labelLine + RowStyle.detailsGap + RowStyle.detailLine) + 2 * Spacing.tight
    /// From one block's top to the next's.
    private static let pitch = blockHeight + Spacing.hairline
    /// Under a day's name.
    private static let nameHeight = ceil(RowStyle.labelLine) + Spacing.tight
    /// Over a later day's name, more than there is under every block.
    private static let betweenDays = Spacing.large - Spacing.hairline
    private static let bottomMargin = Spacing.wide

    override var order: [CalendarEvent] { places.map(\.event) }

    /// With all its events.
    override var leastHeight: CGFloat {
        let events = CGFloat(days.map(\.events.count).reduce(0, +))
        let notes = CGFloat(days.isEmpty ? 1 : days.count { $0.events.isEmpty })
        return Self.topMargin + (CGFloat(days.count) + notes) * Self.nameHeight + events * Self.pitch
            + CGFloat(max(days.count - 1, 0)) * Self.betweenDays + Self.bottomMargin
    }

    func show(_ days: [Day]) {
        self.days = days
        arrange()
    }

    override func arrange() {
        guard bounds.width > 0 else { return }
        let today = LocalDate(.now, in: .current)
        places = []
        names = []
        var top = Self.topMargin
        func addNote() {
            names.append((Self.noEvents, true, top))
            top += Self.nameHeight
        }
        for day in days {
            names.append((DayRun(day.day).name(today: today), false, top))
            top += Self.nameHeight
            for event in day.events {
                let frame = NSRect(x: 0, y: top.rounded(), width: bounds.width, height: Self.blockHeight)
                places.append(Place(event: event, frame: frame, time: event.startTime(on: day.day, showsDay: false)))
                top += Self.pitch
            }
            if day.events.isEmpty { addNote() }
            top += Self.betweenDays
        }
        if days.isEmpty { addNote() }
        fill(isUpdate: true)
    }

    private static let noEvents = "No events"

    // MARK: What's in sight

    /// Puts in what's come into sight.
    func scrolled() {
        guard !isHidden else { return }
        let sight = sight
        if let filled, filled.lowerBound <= max(sight.lowerBound, 0), filled.upperBound >= min(sight.upperBound, bounds.height) { return }
        fill(isUpdate: false)
    }

    /// The part of the list in sight.
    private var sight: ClosedRange<CGFloat> {
        let visible = visibleRect
        return visible.minY...visible.maxY
    }

    /// Puts in the blocks and the names that are in sight, or within its height of it.
    private func fill(isUpdate: Bool) {
        let sight = sight
        let margin = sight.upperBound - sight.lowerBound
        let filled = (sight.lowerBound - margin)...(sight.upperBound + margin)
        self.filled = filled
        let labels = names.filter { filled.overlaps($0.top...($0.top + Self.nameHeight)) }.map { label($0.name, isNote: $0.isNote, top: $0.top) }
        self.labels = Dictionary(labels.map { ($0.stringValue, $0) }, uniquingKeysWith: { first, _ in first })
        show(places.filter { filled.overlaps($0.frame.minY...$0.frame.maxY) }, and: labels, isUpdate: isUpdate)
    }

    private func label(_ name: String, isNote: Bool, top: CGFloat) -> NSTextField {
        let label = labels[name] ?? NSTextField(labelWithString: name)
        let font = isNote ? RowStyle.detail : RowStyle.label
        label.font = font
        label.textColor = isNote ? .secondaryLabelColor : .labelColor
        label.lineBreakMode = .byTruncatingTail
        // The text's own place, which the frame has a little room around.
        let size = label.intrinsicContentSize
        label.frame = label.frame(
            forAlignmentRect: NSRect(
                x: 0, y: (top + font.ascender - label.firstBaselineOffsetFromTop).rounded(), width: min(size.width, bounds.width),
                height: size.height))
        return label
    }

    /// Scrolls to `event`, and to the name it's under when it's the first there, or to the top when it's
    /// the first of all.
    override func reveal(_ event: CalendarEvent) {
        guard let place = places.first(where: { $0.event.selectionID == event.selectionID }) else { return }
        let isFirst = days.contains { $0.events.first?.selectionID == event.selectionID }
        let above =
            event.selectionID == places.first?.event.selectionID ? place.frame.minY : isFirst ? Self.nameHeight + Self.betweenDays : Spacing.small
        scrollToVisible(NSRect(x: 0, y: place.frame.minY - above, width: 1, height: place.frame.height + above + Spacing.small))
    }

    /// The names and the events by where they are, for a screen reader.
    override func accessibilityChildren() -> [Any]? { subviews.sorted { $0.frame.minY < $1.frame.minY } }
}
