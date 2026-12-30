import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A small month, as Calendar's sidebar draws one: six weeks under the weekdays' letters, under the
/// month's name and a button each way, so every month is as tall. The days of the months on either
/// side are grey, and can be picked like any other. Under each day is a dark dot when the page beside it
/// has something of its own then, and one for every calendar that has something on, in the calendar's
/// colour. The days picked are a run: each end has its
/// number in a filled circle, with a grey band between. Today has a ring when it isn't an end.
///
/// A click picks a day, a drag or a Shift-click a run, a double-click a week, and a click on the
/// month's name the whole month. With the keyboard, which a click, Tab or Go to Date… gives it, ← and
/// → go a day and ↑ and ↓ a week, and with Shift they make the run longer or shorter.
///
/// Rows dropped on a day start on it. A day before today takes none, and a day that wouldn't change any
/// of them isn't highlighted. Resting on a button while
/// dragging them goes to the month before or after.
final class MonthGridView: NSView {
    /// Picks days, given with the one of them to keep in sight.
    var pick: (DayRun, LocalDate) -> Void = { _, _ in }
    /// Goes to the month before (-1) or after (1), leaving what's picked.
    var step: (Int) -> Void = { _ in }
    /// Whether rows being dragged can be dropped on a day from today on.
    var canDrop: ([ItemsDrag], LocalDate) -> Bool = { _, _ in false }
    /// Takes rows dropped on a day; false when none of them can start on it.
    var drop: ([ItemsDrag], LocalDate) -> Bool = { _, _ in false }

    private var month: MonthLayout?
    private(set) var picked: DayRun?
    private var today: LocalDate?
    /// The day the rows being dragged would land on.
    private var target: LocalDate? {
        didSet { if target != oldValue { showTarget() } }
    }
    /// The day the rows being dragged are over, whether or not it takes them.
    private var hovered: LocalDate?
    /// The end of the run that stays as it's made longer or shorter, and the end that moves.
    private var anchor: LocalDate?
    private var head: LocalDate?
    /// Whether the mouse is down on a day, so moving it picks a run.
    private var isDragging = false
    private(set) var cells: [MonthDayView] = []
    let name = NSButton()
    let previous = NSButton()
    let next = NSButton()

    private static let topMargin = Spacing.medium
    private static let nameHeight: CGFloat = 20
    private static let lettersTop = topMargin + nameHeight + Spacing.tight
    private static let lettersHeight: CGFloat = 16
    private static let weeksTop = lettersTop + lettersHeight
    private static let weekHeight: CGFloat = 28
    /// How tall it is, with the room over it.
    static let height = weeksTop + CGFloat(MonthLayout.weeks) * weekHeight

    init() {
        super.init(frame: .zero)
        name.font = RowStyle.label
        name.toolTip = "Pick the whole month"
        name.action = #selector(pickMonth)
        for (button, symbol, label, action) in [
            (previous, "chevron.left", "Previous Month", #selector(goBack)), (next, "chevron.right", "Next Month", #selector(goForward)),
        ] {
            button.image = RowStyle.symbol(symbol, size: RowStyle.label.pointSize, label: label)
            button.imagePosition = .imageOnly
            button.toolTip = label
            button.action = action
            button.isSpringLoaded = true
        }
        cells = (0..<MonthLayout.weeks * 7).map { _ in MonthDayView() }
        for button in [name, previous, next] {
            button.isBordered = false
            button.refusesFirstResponder = true
            button.target = self
        }
        for view in [name, previous, next] + cells { addSubview(view) }
        registerForDraggedTypes([ItemsDrag.pasteboardType])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.height) }

    /// Shows `month` with the days of `picked` picked. `filledWords` is what a screen reader says is
    /// on the days the page has something on.
    func show(_ month: MonthLayout, filledWords: String, picked: DayRun, today: LocalDate) {
        self.month = month
        self.picked = picked
        self.today = today
        if anchor.flatMap({ anchor in head.map { DayRun(from: anchor, to: $0) } }) != picked { (anchor, head) = (picked.first, picked.last) }
        let title = month.first.date(in: .current, hour: 12).formatted(.dateTime.month(.wide).year())
        name.title = title
        setAccessibilityLabel(title)
        for (cell, day) in zip(cells, month.days) {
            cell.show(
                day, filledWords: filledWords, isEnd: day.day == picked.first || day.day == picked.last, isPicked: picked.contains(day.day),
                isToday: day.day == today)
        }
        showTarget()
        arrange()
        noteFocusRingMaskChanged()
    }

    // MARK: Layout and drawing

    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        if newSize != old { arrange() }
    }

    /// Where the `column`th day of a week is across the view.
    private func across(_ column: Int) -> (x: CGFloat, width: CGFloat) {
        let left = (CGFloat(column) * bounds.width / 7).rounded()
        return (left, (CGFloat(column + 1) * bounds.width / 7).rounded() - left)
    }

    private func arrange() {
        guard bounds.width > 0 else { return }
        let top = Self.topMargin
        let button = Self.nameHeight
        next.frame = NSRect(x: bounds.width - button, y: top, width: button, height: button)
        previous.frame = NSRect(x: next.frame.minX - Spacing.tight - button, y: top, width: button, height: button)
        let size = name.intrinsicContentSize
        name.frame = name.frame(
            forAlignmentRect: NSRect(
                x: 0, y: (top + (Self.nameHeight - size.height) / 2).rounded(), width: min(size.width, previous.frame.minX - Spacing.small),
                height: size.height))
        for (index, cell) in cells.enumerated() {
            let (x, width) = across(index % 7)
            cell.frame = NSRect(x: x, y: Self.weeksTop + CGFloat(index / 7) * Self.weekHeight, width: width, height: Self.weekHeight)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let calendar = Calendar.current
        let letters = calendar.veryShortStandaloneWeekdaySymbols
        for column in 0..<7 {
            let letter = letters[(calendar.firstWeekday - 1 + column) % 7]
            let words = NSAttributedString(string: letter, attributes: [.font: RowStyle.detail, .foregroundColor: NSColor.secondaryLabelColor])
            let (x, width) = across(column)
            words.draw(at: NSPoint(x: x + (width - words.size().width) / 2, y: Self.lettersTop))
        }
        // The band behind the days of a run, a week at a time.
        guard picked?.isOneDay == false else { return }
        NSColor.unemphasizedSelectedContentBackgroundColor.setFill()
        for week in 0..<MonthLayout.weeks {
            let days = cells[(week * 7)..<(week * 7 + 7)].filter(\.isPicked)
            guard let first = days.first, let last = days.last else { continue }
            let band = convert(first.circleFrame, from: first).union(convert(last.circleFrame, from: last))
            NSBezierPath(roundedRect: band, xRadius: band.height / 2, yRadius: band.height / 2).fill()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: Picking

    @objc private func goBack() { step(-1) }
    @objc private func goForward() { step(1) }

    @objc private func pickMonth() {
        guard let month else { return }
        pick(DayRun.month(of: month.first), anchoredAtFirst: true)
    }

    private func pick(_ run: DayRun, anchoredAtFirst: Bool) {
        (anchor, head) = (run.first, run.last)
        pick(run, run.first)
    }

    /// Picks `day`, or with `extending`, the days from the run's anchor to it.
    func pick(_ day: LocalDate, extending: Bool) {
        let from = extending ? anchor ?? day : day
        (anchor, head) = (from, day)
        pick(DayRun(from: from, to: day), day)
    }

    /// The day at `point`, or nil when it's on none; with `nearest`, the one nearest it.
    func day(at point: NSPoint, nearest: Bool = false) -> LocalDate? {
        guard let month, bounds.width > 0 else { return nil }
        var place = (
            column: Int((point.x * 7 / bounds.width).rounded(.down)), week: Int(((point.y - Self.weeksTop) / Self.weekHeight).rounded(.down))
        )
        if nearest { place = (min(max(place.column, 0), 6), min(max(place.week, 0), MonthLayout.weeks - 1)) }
        guard 0..<7 ~= place.column, 0..<MonthLayout.weeks ~= place.week else { return nil }
        return month.days[place.week * 7 + place.column].day
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isDragging = false
        guard let day = day(at: convert(event.locationInWindow, from: nil)) else { return }
        if event.clickCount == 2 { return pick(AppModel.week(of: day), anchoredAtFirst: true) }
        isDragging = true
        pick(day, extending: event.modifierFlags.contains(.shift))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging, let day = day(at: convert(event.locationInWindow, from: nil), nearest: true), day != head else { return }
        pick(day, extending: true)
    }

    override func mouseUp(with event: NSEvent) { isDragging = false }

    // MARK: Drops

    private func showTarget() {
        for cell in cells { cell.isTargeted = target != nil && cell.day?.day == target }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        hovered = nil
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let day = day(at: convert(sender.draggingLocation, from: nil))
        if day != hovered {
            hovered = day
            target = day.flatMap { day in
                guard let today, day >= today, canDrop(ItemsDrag.read(from: sender.draggingPasteboard), day) else { return nil }
                return day
            }
        }
        return target == nil ? [] : .move
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { (hovered, target) = (nil, nil) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { (hovered, target) = (nil, nil) }
        let drags = ItemsDrag.read(from: sender.draggingPasteboard)
        guard let target, !drags.isEmpty else { return false }
        return drop(drags, target)
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let steps: [NSEvent.SpecialKey: Int] = [.leftArrow: -1, .rightArrow: 1, .upArrow: -7, .downArrow: 7]
        switch event.specialKey {
        case .tab?: window?.selectNextKeyView(self)
        case .backTab?: window?.selectPreviousKeyView(self)
        case let key?:
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]), let days = steps[key], let anchor, let head else {
                return super.keyDown(with: event)
            }
            if event.modifierFlags.contains(.shift) {
                pick(head.adding(days: days), extending: true)
            } else {
                let run = DayRun(from: anchor, to: head)
                pick((days < 0 ? run.first : run.last).adding(days: days), extending: false)
            }
        default: super.keyDown(with: event)
        }
    }

    // MARK: Focus

    /// The circle of the end of the run that the keyboard moves.
    private var headCircle: NSRect {
        cells.first { $0.day?.day == head }.map { convert($0.circleFrame, from: $0) } ?? .zero
    }

    override var focusRingMaskBounds: NSRect { headCircle }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: headCircle).fill() }
}

/// A day of a `MonthGridView`: its number, and under it the page's dot, then one for each calendar with
/// something on. The grid takes its clicks.
final class MonthDayView: NSView {
    private(set) var day: MonthLayout.Day?
    /// Whether it's the first or last of the days picked, and whether it's one of them.
    private(set) var isEnd = false
    private(set) var isPicked = false
    private var isToday = false
    /// Whether rows being dragged would land on it.
    var isTargeted = false {
        didSet { if isTargeted != oldValue { needsDisplay = true } }
    }
    private var colors: [NSColor] = []

    /// The size of the circle round a picked day's number, and of a dot.
    private static let circle: CGFloat = 20
    private static let dot: CGFloat = 4

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override var isFlipped: Bool { true }

    func show(_ day: MonthLayout.Day, filledWords: String, isEnd: Bool, isPicked: Bool, isToday: Bool) {
        self.day = day
        self.isEnd = isEnd
        self.isPicked = isPicked
        self.isToday = isToday
        colors = (day.isFilled ? [.labelColor] : []) + day.calendars.map { CalendarFeed.shared.color(of: $0).map { NSColor($0) } ?? .systemGray }
        let date = day.day.date(in: .current, hour: 12).formatted(Date.FormatStyle().weekday(.wide).day().month(.wide))
        let events = day.eventCount == 0 ? "no events" : day.eventCount == 1 ? "1 event" : "\(day.eventCount.formatted()) events"
        setAccessibilityLabel(
            ([date, isToday ? "today" : nil, day.isFilled ? filledWords : nil, events] as [String?]).compactMap(\.self).joined(separator: ", "))
        setAccessibilitySelected(isPicked)
        needsDisplay = true
    }

    var circleFrame: NSRect {
        NSRect(x: ((bounds.width - Self.circle) / 2).rounded(), y: 1, width: Self.circle, height: Self.circle)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityPerformPress() -> Bool {
        guard let day, let grid = superview as? MonthGridView else { return false }
        grid.pick(day.day, extending: false)
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let day else { return }
        let circle = circleFrame
        if isEnd {
            Tone.ink.setFill()
            NSBezierPath(ovalIn: circle).fill()
        } else if isToday {
            NSColor.labelColor.setStroke()
            NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        if isTargeted {
            DropLook.fill.setFill()
            NSBezierPath(ovalIn: circle).fill()
            let outline = NSBezierPath(ovalIn: circle.insetBy(dx: DropLook.outlineWidth / 2, dy: DropLook.outlineWidth / 2))
            outline.lineWidth = DropLook.outlineWidth
            DropLook.outline.setStroke()
            outline.stroke()
        }
        let color: NSColor = isEnd ? Tone.onInk : day.isInMonth ? .labelColor : .secondaryLabelColor
        let font = isEnd || isToday ? NSFont.figures(.label) : RowStyle.figures
        let number = NSAttributedString(string: day.day.day.formatted(), attributes: [.font: font, .foregroundColor: color])
        // Figures are as tall as capitals, so half of that is under the circle's middle.
        let baseline = circle.midY + font.capHeight / 2
        number.draw(at: NSPoint(x: circle.midX - number.size().width / 2, y: baseline - font.ascender))

        guard !colors.isEmpty else { return }
        // Dots are closer together when there are too many for the day's width.
        let gaps = CGFloat(colors.count - 1)
        let pitch = gaps == 0 ? 0 : min(Self.dot + Spacing.hairline, (bounds.width - Self.dot - Spacing.tight) / gaps)
        var x = circle.midX - (gaps * pitch + Self.dot) / 2
        for color in colors {
            (day.isInMonth ? color : color.withAlphaComponent(0.5)).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: circle.maxY + 1, width: Self.dot, height: Self.dot)).fill()
            x += pitch
        }
    }
}
