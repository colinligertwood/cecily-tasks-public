import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// Calendar events as blocks (`DayBlock`), placed by a subclass: a day's to scale (`DayView`), or in
/// a list (`EventListView`).
///
/// It's used as a list is, with the list's own actions. A click selects an event, or none when it's
/// on no event, a double-click or Return opens one, and an event has its row's menu. With the
/// keyboard, which Tab gives it, ↑ and ↓ go from one event to the next. Rows dropped on an event are
/// raised at its meeting.
class EventBlocksView: NSView {
    /// Where a block is, the event it's for, the time it says when it says one, and the later blocks
    /// that lie over it, in its own coordinates.
    struct Place {
        let event: CalendarEvent
        let frame: NSRect
        var time: String?
        var over: [NSRect] = []
    }

    /// Over the first of what it shows.
    static let topMargin = Spacing.medium

    /// The IDs selected in the window, the events' among them.
    var selection: Set<UUID> = [] { didSet { if selection != oldValue { showSelection() } } }
    /// Selects the events with these IDs.
    var select: (Set<UUID>) -> Void = { _ in }
    /// What a list does with its selection and the keyboard.
    var actions = ItemTableActions()
    /// Whether events that are over are faded.
    var fades = true
    /// Raises the rows dropped on an event at its meeting; false when they can't be.
    var drop: ([ItemsDrag], CalendarEvent) -> Bool = { _, _ in false }
    /// How many things there are to raise at an event's meeting.
    var toRaise: (CalendarEvent) -> Int = { _ in 0 }

    private(set) var blocks: [DayBlock] = []
    /// The key being interpreted, handed on when it isn't one of the view's.
    private var interpreting: NSEvent?

    /// The events in the order the arrow keys go through them.
    var order: [CalendarEvent] { blocks.map(\.event) }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel(AgendaEvents.heading)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override var isFlipped: Bool { true }

    /// Puts the events where they go at the view's size.
    func arrange() {}

    /// Whether going down with no event selected can start at `event`.
    func isFirstToSelect(_ event: CalendarEvent) -> Bool { !event.isPast(at: .now) }

    /// How tall it is with everything it shows, at the least.
    var leastHeight: CGFloat { 0 }

    /// Brings `event` into view.
    func reveal(_ event: CalendarEvent) {}

    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        if newSize != old { arrange() }
    }

    /// Shows a block at each of `places`, later ones in front, and `others`. An event that stays
    /// keeps its block, so what's happening in it, such as its menu or a drag over it, goes on, and
    /// is drawn again only when `isUpdate`.
    func show(_ places: [Place], and others: [NSView], isUpdate: Bool = true) {
        let now = Date.now
        var unused = Dictionary(blocks.map { ($0.event.selectionID, $0) }, uniquingKeysWith: { first, _ in first })
        blocks = places.map { place in
            let kept = unused.removeValue(forKey: place.event.selectionID)
            let block = kept ?? DayBlock(place.event)
            if kept == nil || isUpdate {
                block.show(place, isPast: fades && place.event.isPast(at: now), toRaise: toRaise(place.event))
            }
            block.frame = place.frame
            return block
        }
        let views = blocks + others
        if subviews != views { subviews = views }
        showSelection()
    }

    // MARK: Selection

    private func showSelection() {
        for block in blocks { block.isSelected = selection.contains(block.event.selectionID) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if !selection.isEmpty { select([]) }
    }

    /// A click on the block of the event with `id`: selects it, or with ⌘ adds it to the selection
    /// or takes it out; a double-click opens it.
    func clicked(_ id: UUID, with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.modifierFlags.contains(.command) {
            select(selection.symmetricDifference([id]))
        } else if event.clickCount == 2 {
            actions.open([id])
        } else if event.clickCount == 1, selection != [id] {
            select([id])
        }
    }

    /// The menu of the event with `id`: the selected ones' when it's one of them.
    func menuItems(for id: UUID) -> [RowMenuItem] {
        actions.menu(selection.contains(id) ? selection : [id])
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }
    /// Tab skips it when there are no events.
    override var canBecomeKeyView: Bool { super.canBecomeKeyView && !order.isEmpty }

    /// Arriving with Tab with no event selected selects the first that isn't over.
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let event = NSApp.currentEvent, event.type == .keyDown, event.specialKey == .tab || event.specialKey == .backTab,
            !order.contains(where: { selection.contains($0.selectionID) })
        {
            step(by: 1)
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        interpreting = event
        interpretKeyEvents([event])
        interpreting = nil
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(moveUp(_:)): step(by: -1)
        case #selector(moveDown(_:)): step(by: 1)
        case #selector(moveLeft(_:)): if !actions.arrow(.leftArrow, []) { passOn() }
        case #selector(moveRight(_:)): if !actions.arrow(.rightArrow, []) { passOn() }
        case #selector(insertNewline(_:)): if !selection.isEmpty { actions.open(selection) }
        case #selector(insertTab(_:)): window?.selectNextKeyView(self)
        case #selector(insertBacktab(_:)): window?.selectPreviousKeyView(self)
        case #selector(cancelOperation(_:)):
            if selection.isEmpty {
                nextResponder?.tryToPerform(selector, with: nil)
            } else {
                actions.clear()
            }
        default: passOn()
        }
    }

    override func insertText(_ string: Any) {
        if string as? String == " ", actions.space() { return }
        passOn()
    }

    /// Hands the key being interpreted on to what's behind the view, once.
    private func passOn() {
        guard let event = interpreting else { return }
        interpreting = nil
        super.keyDown(with: event)
    }

    /// Selects the event `step` after the one selected, stopping at the first and the last; with
    /// none selected, going down, the first that isn't over, and going up, the last.
    private func step(by step: Int) {
        let order = order
        guard !order.isEmpty else { return }
        let selected = order.indices.filter { selection.contains(order[$0].selectionID) }
        let next: Int
        if let from = step > 0 ? selected.last : selected.first {
            next = min(max(from + step, 0), order.count - 1)
        } else if step > 0 {
            next = order.firstIndex(where: isFirstToSelect) ?? 0
        } else {
            next = order.count - 1
        }
        select([order[next].selectionID])
        reveal(order[next])
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    override func accessibilitySelectedChildren() -> [Any]? { blocks.filter(\.isSelected) }
}
