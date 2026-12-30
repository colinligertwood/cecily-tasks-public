import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Agenda, as the Mac shows it, a stop at a time: Today, This Week, Next Week, and Later. A stop has
/// the calendars' events, when they're shown, then what there is to do, what's due and then what's
/// scheduled, and what to follow up, each a group under its heading. Today keeps the day's events that are over, lighter, and
/// folds them away behind a line when there are enough. Each stop shows its first few events,
/// with a line for the rest, or every one while the line at the end of Calendar's heading has
/// them all shown. An event's row opens the event, and an item's opens the item, and is swiped as
/// every list's are.
struct PhoneAgendaView: View {
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @Query(filter: Timeline.items) private var items: [Item]
    @State private var chosen = TimelineStop.Kind.today
    @State private var opened: UUID?
    @State private var openedEvent: CalendarEvent?
    /// When the events were last worked out, moved on as each one ends.
    @State private var clock = Date.now

    var body: some View {
        let stops = Timeline.fourStops(today: day.today, weekStart: Calendar.current.firstWeekday)
        let stop = stops.first { $0.kind == chosen } ?? stops[0]
        let feed = CalendarFeed.shared
        let now = max(clock, .now)
        let events = feed.isOn ? AgendaEvents.events(feed.events, on: stop, today: day.today, now: now, showsPast: choices.showsDone) : []
        let isOver: (CalendarEvent) -> Bool = { stop.kind == .today && $0.isPast(at: now) }
        let parts = Timeline.parts(
            of: stop, Timeline.placements(items, today: day.today, doneSince: choices.doneSince(in: day)), today: day.today)
        let toDo = choices.rows(parts.toDo, standsAlone: true, in: day, place: Self.place("toDo", in: stop.kind))
        let followUp = choices.rows(parts.followUp, standsAlone: true, in: day, place: Self.place("followUp", in: stop.kind))
        PhoneItemTable(
            sections: calendar(events, days: stop.kind == .today ? nil : max(stop.first, day.today), isOver: isOver)
                + [
                    part(AgendaPart.toDo.heading, "toDo", toDo, in: stop.kind),
                    part(AgendaPart.followUp.heading, "followUp", followUp, in: stop.kind),
                ].compactMap(\.self), open: { opened = $0 }
        )
        .overlay {
            if events.isEmpty, parts.isEmpty {
                let empty = stop.empty(today: day.today)
                PhoneEmptyList(title: empty.title, symbol: "calendar", description: empty.line)
            }
        }
        .safeAreaBar(edge: .top) {
            PhoneStrip(values: stops.map(\.kind), chosen: Binding(get: { stop.kind }, set: { chosen = $0 })) { kind in
                stops.first { $0.kind == kind }?.heading(today: day.today) ?? ""
            }
        }
        .navigationTitle("Agenda")
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationDestination(item: $opened) { PhoneItemView(id: $0) }
        .navigationDestination(item: $openedEvent) { PhoneEventView(event: $0) }
        .phoneViewMenu()
        .task(id: AgendaEvents.nextEnd(of: feed.events, after: now)) {
            guard let end = AgendaEvents.nextEnd(of: feed.events, after: .now) else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 1))
            guard !Task.isCancelled else { return }
            clock = .now
        }
    }

    /// The stop's events, those over lighter, the first few of them while they're folded, those
    /// over hidden first, with Show All, or Show Less, at the end of Calendar's heading. On a stop
    /// of several days, from `days`, the heading names the first day under Calendar, and each later
    /// day's events are under a line naming the day, which the heading names once it's scrolled up
    /// under it, so their times have no day of their own.
    private func calendar(_ all: [CalendarEvent], days first: LocalDate?, isOver: (CalendarEvent) -> Bool) -> [PhoneTableSection] {
        let folded = AgendaEvents.folded(all, isOpenedOut: choices.showsAllEvents, isOver: isOver)
        guard !folded.shown.isEmpty || folded.hidden > 0 else { return [] }
        var entries: [PhoneTableEntry] = []
        var lines: [PhoneListPart.Line] = [.init(name: AgendaEvents.heading)]
        var named: LocalDate?
        for event in folded.shown {
            if let first {
                let day = max(event.firstDay, first)
                if named == nil {
                    lines.append(.init(name: PhoneRowText.dayName(day), isSub: true, isDay: true))
                } else if day != named {
                    entries.append(.day(day, title: PhoneRowText.day(day)))
                }
                named = day
            }
            entries.append(PhoneRowText.entry(event, showsDay: false, isPast: isOver(event)) { openedEvent = $0 })
        }
        let action =
            AgendaEvents.folds(all, isOver: isOver)
            ? PhoneHeaderAction(title: AgendaEvents.showAllTitle(of: all.count, isOpenedOut: choices.showsAllEvents)) { [choices] in
                choices.showsAllEvents.toggle()
            } : nil
        return [
            PhoneTableSection(
                id: "calendar", lines: lines, entries: entries, dropsBetween: false, drags: false, action: action)
        ]
    }

    /// Where the tasks' arrows in a stop's group open their subtasks.
    private static func place(_ part: String, in stop: TimelineStop.Kind) -> String {
        "agenda/\(stop)/\(part)"
    }

    private func part(_ name: String, _ id: String, _ rows: [ListRow], in stop: TimelineStop.Kind) -> PhoneTableSection? {
        guard !rows.isEmpty else { return nil }
        return PhoneTableSection(
            id: id, place: Self.place(id, in: stop), lines: [.init(name: name)], entries: rows.map(PhoneTableEntry.item),
            group: DropGroup(id: "agenda-\(id)", headings: []))
    }
}
