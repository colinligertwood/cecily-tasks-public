import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The main window's right column, beside every page: a month, which picks the days the window is on
/// (`AppModel.days`), over the calendar events of those days. A single day's are to scale
/// (`DayView`), filling what's left of the column's height, and several days' in a list
/// (`EventListView`). The month stays where it is, and what's under it scrolls when it's taller than
/// its room. A day has a dot when the page has something of its own on it: entries beside the Journal,
/// and what there is to do or follow up beside every other page. Tasks dropped on an event are raised
/// at its meeting, and on a day, start on it. While the calendars can't be read,
/// the month still picks days, and under it is a way to allow it.
final class CalendarColumn: NSViewController {
    private let model: AppModel
    /// The calendars' events, whether they can be read, and a request for those on other days.
    private let events: () -> [CalendarEvent]
    private let access: () -> CalendarFeed.Access
    private let read: ([DayRun]) -> Void
    private let raising = ListFeed(MeetingCounts())
    /// The days with something to do or follow up, and while the Journal is showing, those with
    /// something in it.
    private let toDo = ListFeed(Set<LocalDate>())
    private let journal = JournalDays()
    let scrollView = CalendarScrollView()
    private let document = RowView()
    let day = DayView()
    let list = EventListView()
    let grid = MonthGridView()
    private let emptyScreen = EmptyPageView()
    /// The line under the month while events have scrolled up to it.
    private let line = NSBox()
    private var views: [EventBlocksView] { [day, list] }
    /// The days whose events are on screen.
    private var shown: DayRun?
    /// When the events are drawn again: the moment what's over changes.
    private var clockTimer: (end: Date, timer: Timer)?

    /// The room on each side of the month and the events.
    private static let margin = Spacing.large

    init(
        model: AppModel, access: @escaping () -> CalendarFeed.Access = { CalendarFeed.shared.access },
        events: @escaping () -> [CalendarEvent] = { CalendarFeed.shared.events },
        read: @escaping ([DayRun]) -> Void = { CalendarFeed.shared.read($0) }
    ) {
        self.model = model
        self.access = access
        self.events = events
        self.read = read
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    isolated deinit {
        clockTimer?.timer.invalidate()
    }

    override func loadView() {
        let view = NSView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = document
        for part in views { document.addSubview(part) }
        list.isHidden = true
        emptyScreen.isHidden = true
        line.boxType = .separator
        line.isHidden = true
        for part in [grid, scrollView, emptyScreen, line] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        var constraints = [
            grid.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.margin),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin),
            grid.heightAnchor.constraint(equalToConstant: MonthGridView.height),
            line.topAnchor.constraint(equalTo: grid.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ]
        for part in [scrollView, emptyScreen] as [NSView] {
            constraints += [
                part.topAnchor.constraint(equalTo: grid.bottomAnchor), part.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                part.leadingAnchor.constraint(equalTo: view.leadingAnchor), part.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        self.view = view

        scrollView.tiled = { [weak self] in self?.fit() }
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        let model = model
        model.mainWindow.monthGrid = grid
        grid.pick = { model.pick($0, showing: $1) }
        grid.step = { model.showMonth(of: model.month.adding(months: $0)) }
        grid.canDrop = { model.canStart($0, on: $1) }
        grid.drop = { model.start($0, on: $1) }
        for part in views {
            part.select = { model.selection = $0 }
            part.drop = { model.drop($0, on: $1) }
            part.toRaise = { [weak self] in self?.raising.rows[$0] ?? 0 }
        }
        raising.start(model: model, filter: ReferenceList.openNotes, shown: { _ in [] }, work: { MeetingCounts($0, today: $1.today) })
        toDo.start(model: model, filter: AgendaRows.filter, shown: { _ in [] }, work: { AgendaRows.days(with: $0, model: $1) })
        keepUpdated { [weak self] in self?.renderMonth() }
        keepUpdated { [weak self] in self?.render() }
        keepUpdated { [weak self] in
            guard let self else { return }
            for part in views { part.selection = model.selection }
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        raising.show(in: view.window)
        toDo.show(in: view.window)
        journal.show(in: view.window)
    }

    // MARK: Drawing

    /// Draws the month, with the days picked.
    private func renderMonth() {
        let (days, month) = (model.days, model.month)
        let weekStart = Calendar.current.firstWeekday
        let shown = MonthLayout.run(month, weekStart: weekStart)
        read([shown, days])
        let isJournal = model.page == .journal
        journal.show(isJournal ? shown : nil, model: model)
        let layout = MonthLayout(
            month, events: access() == .granted ? events() : [], filled: isJournal ? journal.days : toDo.rows, weekStart: weekStart)
        grid.show(layout, filledWords: isJournal ? "journal entries" : "things to do", picked: days, today: model.today)
    }

    /// Draws the events of the days picked.
    private func render() {
        let days = model.days
        let access = access()
        let events = access == .granted ? events() : []
        scrollView.isHidden = access != .granted
        emptyScreen.isHidden = access == .granted
        if access != .granted { emptyScreen.show(Self.noAccess(isRefused: access == .refused)) }

        let isNew = days != shown
        shown = days
        let order = show(events, on: days)
        shows(Set(order.map(\.selectionID)))
        let actions = ItemTableActions.forRows(
            [], events: order, order: order.map(\.selectionID),
            selection: Binding(get: { [model] in model.selection }, set: { [model] in model.selection = $0 }), model: model,
            arrow: { [model] key, _ in
                model.stepDays(by: key == .leftArrow ? -1 : 1)
                return true
            })
        for part in views { part.actions = actions }
        fit()
        if isNew { scrollToTop() }
        waitForNextChange()
    }

    /// What it says while the calendars can't be read, with a button that asks for access, or when
    /// that's been refused, opens System Settings, where it's allowed.
    private static func noAccess(isRefused: Bool) -> EmptyPage {
        EmptyPage(
            "No calendar yet", symbol: "calendar", line: "Cecily can't see your calendars.",
            button: isRefused
                ? ("Open System Settings", { CalendarSettings.openPrivacySettings() })
                : ("Allow Access…", { CalendarFeed.shared.askIfNeeded() }))
    }

    /// Tells the window the events the column shows. A selected event that it no longer shows isn't
    /// selected any more.
    private func shows(_ events: Set<UUID>) {
        let gone = model.mainWindow.calendarEvents.subtracting(events)
        model.mainWindow.calendarEvents = events
        if !gone.isEmpty, !model.selection.isDisjoint(with: gone) { model.selection.subtract(gone) }
    }

    /// Shows those of `events` on `days`, and gives them in order. Those that are over fade while
    /// today is one of the days.
    private func show(_ events: [CalendarEvent], on days: DayRun) -> [CalendarEvent] {
        change(to: days.isOneDay ? day : list)
        for part in views { part.fades = days.contains(model.today) }
        if days.isOneDay {
            let events = MonthLayout.events(AgendaEvents.events(events, on: days), on: days.first)
            day.show(DayView.Day(day: days.first, isToday: days.first == model.today, events: events))
            return events
        }
        let events = AgendaEvents.events(events, on: days)
        list.show(AgendaEvents.byDay(events, on: days).map { EventListView.Day(day: $0.day, events: $0.events) })
        return events
    }

    /// Shows `part` of the day and the list, and hides the other, which hands it the keyboard.
    private func change(to part: EventBlocksView) {
        guard let other = views.first(where: { $0 !== part }), part.isHidden || !other.isHidden else { return }
        let hadKeyboard = view.window?.firstResponder === other
        part.isHidden = false
        other.isHidden = true
        if hadKeyboard { view.window?.makeFirstResponder(part) }
    }

    // MARK: Layout

    /// Makes the events as wide as the column, less its margins, and as tall as the room under the
    /// month, or taller when they need it.
    private func fit() {
        let size = scrollView.contentSize
        guard size.width > 2 * Self.margin, size.height > 0 else { return }
        let part: EventBlocksView = list.isHidden ? day : list
        let height = max(size.height.rounded(.down), part.leastHeight)
        if document.frame.size != NSSize(width: size.width, height: height) {
            document.setFrameSize(NSSize(width: size.width, height: height))
        }
        part.frame = NSRect(x: Self.margin, y: 0, width: size.width - 2 * Self.margin, height: height)
        scrolled()
    }

    private func scrollToTop() {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 0))
        scrollView.reflectScrolledClipView(clip)
    }

    @objc private func scrolled() {
        line.isHidden = scrollView.isHidden || scrollView.contentView.bounds.minY <= 0
        list.scrolled()
    }

    /// Draws the events again once what's over has changed.
    private func waitForNextChange() {
        let end = AgendaEvents.nextEnd(of: events(), after: .now)
        guard end != clockTimer?.end else { return }
        clockTimer?.timer.invalidate()
        clockTimer = nil
        guard let end else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: max(end.timeIntervalSinceNow + 1, 1), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.clockTimer = nil
                self?.render()
            }
        }
        clockTimer = (end, timer)
    }
}

/// The calendar's scroll view, which says when it has laid out what's in it, and again when that
/// shows or hides the scroller, which changes the room there is.
final class CalendarScrollView: NSScrollView {
    var tiled: () -> Void = {}
    private var isTiling = false

    override func tile() {
        super.tile()
        guard !isTiling else { return }
        isTiling = true
        defer { isTiling = false }
        let size = contentSize
        tiled()
        if contentSize != size { tiled() }
    }
}
