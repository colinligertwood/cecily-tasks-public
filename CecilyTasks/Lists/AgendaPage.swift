import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Agenda, today and what's ahead: what there is to do on the days picked in the window's calendar
/// (`CalendarColumn`), what's due and then what starts, and what to follow up. The calendar has the
/// days' events, and the window's subtitle names the days. In the weekly review, the next four weeks
/// in one list, under their stops, each with its first few events, which say how many things there
/// are to raise at their meetings.
final class AgendaPage: ListPageController {
    /// Agenda's items and the rows of the days picked, worked out from the store outside the page.
    private let agenda = ListFeed(AgendaRows())
    private let clock = AgendaClock()
    private let daysHolder = RowHolder<AgendaPart, AgendaPart>()
    private let weeksHolder = RowHolder<TimelineStop, TimelineStop>()
    /// The calendars' events, none while they're off.
    private let calendarEvents: () -> [CalendarEvent]
    /// When the clock is next moved on: the moment the next event ends.
    private var clockTimer: (end: Date, timer: Timer)?

    init(model: AppModel, events: @escaping () -> [CalendarEvent] = { CalendarFeed.shared.events }) {
        calendarEvents = events
        super.init(.agenda, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    isolated deinit {
        clockTimer?.timer.invalidate()
    }

    override func start() {
        let weekStart = Calendar.current.firstWeekday
        agenda.start(model: model, filter: AgendaRows.filter, shown: \.shown, work: { AgendaRows($0, model: $1, weekStart: weekStart) })
    }

    override func appeared(in window: NSWindow?) {
        agenda.show(in: window)
    }

    override func content() -> Content {
        model.isReviewing ? fourWeeks() : picked()
    }

    override func didRender() {
        moveClock()
    }

    /// Moves the clock on once the next event ends, drawing the page again.
    private func moveClock() {
        let end = AgendaEvents.nextEnd(of: calendarEvents(), after: .now)
        guard end != clockTimer?.end else { return }
        clockTimer?.timer.invalidate()
        clockTimer = nil
        guard let end else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: max(end.timeIntervalSinceNow + 1, 1), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.clockTimer = nil
                self?.clock.now = .now
            }
        }
        clockTimer = (end, timer)
    }

    /// The list of the days picked.
    private func picked() -> Content {
        let model = model
        let days = agenda.rows.days ?? model.days
        let parts = daysHolder.rows(agenda.rows.parts, hold: model.hold, key: \.self).filter { !$0.1.isEmpty }
        var content = Content(
            sections: parts.map { part, rows in
                ItemTableSection(
                    id: "\(part)", header: ItemTableHeader(part.heading, note: part == .toDo ? progress(on: days) : nil), rows: rows,
                    dropGroup: DropGroup(id: "agenda-\(part)", headings: []),
                    budget: part.budget(on: days))
            },
            values: agenda.values, items: parts.flatMap { $0.1.map(\.item) }, arrangeable: parts.map(\.1),
            subtitle: days.name(today: model.today))
        if agenda.isLoaded, parts.isEmpty {
            let now = max(clock.now, .now)
            let isAhead = AgendaEvents.events(calendarEvents(), on: days).contains { $0.lastDay >= model.today && !$0.isPast(at: now) }
            let empty = days.last >= model.today && isAhead ? .nothingToDo : days.empty(today: model.today, weekStart: Calendar.current.firstWeekday)
            content.empty = EmptyPage(empty.title, symbol: Page.agenda.symbol, line: empty.line)
        }
        return content
    }

    /// How much of today's To Do is done, once something is, when today is all that's picked.
    private func progress(on days: DayRun) -> String? {
        let (done, count) = agenda.rows.progress
        guard days == DayRun(model.today), done > 0 else { return nil }
        return Timeline.progressWords(done: done, of: count)
    }

    /// The next four weeks, under the stops of the widest layout that have something then.
    private func fourWeeks() -> Content {
        let model = model
        let stops = Timeline.layouts(today: model.today, weekStart: Calendar.current.firstWeekday).last ?? []
        let rowsByStop = agenda.rows.ahead
        let eventsByStop = Dictionary(
            AgendaEvents.ahead(stops, calendarEvents(), today: model.today, now: .now).map { ($0.stop, $0.events) },
            uniquingKeysWith: +)
        let held = weeksHolder.rows(stops.map { ($0, rowsByStop[$0] ?? []) }, hold: model.hold, key: \.self)
        let weeks = held.map { stop, rows in
            let all = eventsByStop[stop] ?? []
            return (stop: stop, events: AgendaEvents.folded(all, isOpenedOut: model.showsAllEvents).shown, rows: rows, all: all)
        }
        .filter { !$0.events.isEmpty || !$0.rows.isEmpty }
        var content = Content(
            sections: weeks.map { week in
                ItemTableSection(
                    id: week.stop.id,
                    header: ItemTableHeader(
                        week.stop.heading(today: model.today), action: AgendaEvents.folds(week.all) ? showAll(week.all.count) : nil),
                    entries: eventEntries(week.events, of: week.stop) + week.rows.map { ItemTableEntry(row: $0) })
            },
            values: agenda.values, items: weeks.flatMap { $0.rows.map(\.item) }, events: weeks.flatMap(\.events),
            order: weeks.flatMap { $0.events.map(\.selectionID) + $0.rows.map(\.item.id) }, drags: false, subtitle: "Next four weeks")
        if agenda.isLoaded, weeks.isEmpty {
            content.empty = EmptyPage(.reviewAhead, on: model.today, symbol: Page.agenda.symbol)
        }
        return content
    }

    /// The button for a stop's `count` events: Show All, with how many there are, while some are
    /// hidden, or Show Less while every stop's show.
    private func showAll(_ count: Int) -> ItemTableHeader.Action {
        ItemTableHeader.Action(title: AgendaEvents.showAllTitle(of: count, isOpenedOut: model.showsAllEvents)) { [model] in
            model.showsAllEvents.toggle()
        }
    }

    /// The rows of `events` in the table, their times in one column. On a stop of several days, each day's events are under a line naming the day, so their times have
    /// no day of their own.
    private func eventEntries(_ events: [CalendarEvent], of stop: TimelineStop) -> [ItemTableEntry] {
        let days = AgendaEvents.byDay(events, on: stop, today: model.today)
        let times = days.map { day, events in events.map { $0.startTime(on: day, showsDay: false) } }
        let width = EventRowCell.width(ofTimes: times.flatMap(\.self))
        let dayName = Date.FormatStyle().weekday(.wide).day().month(.wide)
        var entries: [ItemTableEntry] = []
        for ((day, events), times) in zip(days, times) {
            if !stop.isOneDay {
                entries.append(
                    ItemTableEntry(
                        id: AgendaEvents.dayLineID(for: stop, day: day), row: .dayLine(day.date(in: .current, hour: 12).formatted(dayName))))
            }
            for (event, time) in zip(events, times) {
                let line = EventLine(time: time, timeWidth: width, toRaise: agenda.rows.toRaise[event])
                entries.append(ItemTableEntry(id: event.selectionID, row: .event(event, line: line)))
            }
        }
        return entries
    }
}
