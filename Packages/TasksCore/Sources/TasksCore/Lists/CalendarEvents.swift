import Foundation
import SwiftData

/// How far ahead Agenda shows a calendar's events.
public enum CalendarReach: String, CaseIterable, Sendable {
    /// On every stop.
    case always
    /// Only on Today, the six days after it, This Week and Next Week.
    case thisWeek
    case off

    /// What a calendar starts with.
    public static let initial = CalendarReach.thisWeek
}

/// An event from one of the device's calendars, as Agenda shows it.
public struct CalendarEvent: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    /// Whether it's an all-day event, or a timed one that runs from midnight to midnight, or to the
    /// last minute before it, and so is shown as one.
    public let isAllDay: Bool
    public let calendarID: String
    public let reach: CalendarReach
    /// The series it belongs to, the same on every device: a repeating event's occurrences share
    /// it. Empty when the calendar doesn't give one.
    public let seriesID: String
    public let isRecurring: Bool
    public let isCancelled: Bool
    public let firstDay: LocalDate
    public let lastDay: LocalDate

    /// An event's days are those it covers in `calendar`; one that ends at midnight ends the day
    /// before.
    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool, calendarID: String, reach: CalendarReach, seriesID: String = "",
        isRecurring: Bool = false, isCancelled: Bool = false, in calendar: Calendar
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.calendarID = calendarID
        self.reach = reach
        self.seriesID = seriesID
        self.isRecurring = isRecurring
        self.isCancelled = isCancelled
        firstDay = LocalDate(start, in: calendar)
        lastDay = max(firstDay, LocalDate(end.addingTimeInterval(-1), in: calendar))
        self.isAllDay = isAllDay || Self.fills(firstDay...lastDay, from: start, to: end, in: calendar)
    }

    /// Whether it lasts the whole of `day`: an all-day event, or a timed one that starts by its
    /// first minute and goes on to its last.
    public func fills(_ day: LocalDate, in calendar: Calendar) -> Bool {
        isAllDay || Self.fills(day...day, from: start, to: end, in: calendar)
    }

    private static func fills(_ days: ClosedRange<LocalDate>, from start: Date, to end: Date, in calendar: Calendar) -> Bool {
        let minute: TimeInterval = 60
        return start < days.lowerBound.date(in: calendar).addingTimeInterval(minute)
            && end >= days.upperBound.adding(days: 1).date(in: calendar).addingTimeInterval(-minute)
    }

    /// Whether it's a timed event that has ended by `now`. An all-day event lasts its day.
    public func isPast(at now: Date) -> Bool {
        !isAllDay && end <= now
    }

    /// Its ID as a UUID, the same each time, so its row can be selected among items' rows.
    public var selectionID: UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        for (index, byte) in Self.digest(id).enumerated() { bytes[index % 16] ^= byte }
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }

    /// Two 64-bit FNV-1a hashes of `text`, the second seeded differently, as 16 bytes.
    private static func digest(_ text: String) -> [UInt8] {
        func fnv(_ seed: UInt64) -> UInt64 {
            text.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        }
        return [fnv(0xcbf2_9ce4_8422_2325), fnv(0x8422_2325_cbf2_9ce4)].flatMap { value in
            (0..<8).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
    }
}

extension CalendarEvent {
    /// Its title, or "Untitled" when it has none.
    public var displayTitle: String { title.isEmpty ? "Untitled" : title }

    /// For its details, with the start and end: "Thu 29 Oct, 10:00–10:30", "Thu 29 Oct, All Day",
    /// "29 Oct to 31 Oct, All Day", or for a timed event over more than a day, "Thu 29 Oct, 22:00
    /// to Fri 30 Oct, 01:00".
    public var fullWhen: String {
        let day = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
        let date = Date.FormatStyle().day().month(.abbreviated)
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        if isAllDay {
            if lastDay != firstDay {
                return "\(firstDay.date(in: .current, hour: 12).formatted(date)) to \(lastDay.date(in: .current, hour: 12).formatted(date)), All Day"
            }
            return "\(start.formatted(day)), All Day"
        }
        if lastDay != firstDay { return "\(start.formatted(day)), \(start.formatted(time)) to \(end.formatted(day)), \(end.formatted(time))" }
        return "\(start.formatted(day)), \(start.formatted(time))–\(end.formatted(time))"
    }

    /// For its row: when it starts and ends, "9:30 AM – 10:00 AM", or "All Day"; with the day,
    /// "Tue 12 Nov, 9:30 AM – 10:00 AM" or "Tue 12 Nov"; the end with its day when it ends on
    /// another, "10:00 PM – Wed 13 Nov, 1:00 AM"; and an all-day event of several days from its first
    /// day to its last, "Tue 12 Nov – Thu 14 Nov".
    public func when(showsDay: Bool) -> String {
        let day = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        let named = { (date: LocalDate) in date.date(in: .current, hour: 12).formatted(day) }
        if isAllDay {
            if lastDay != firstDay { return "\(named(firstDay)) – \(named(lastDay))" }
            return showsDay ? start.formatted(day) : "All Day"
        }
        let starts = showsDay ? "\(start.formatted(day)), \(start.formatted(time))" : start.formatted(time)
        let ends = lastDay != firstDay ? "\(named(lastDay)), \(end.formatted(time))" : end.formatted(time)
        return "\(starts) – \(ends)"
    }

    /// For a row of one line, under `day`: when it starts, "9:30 AM", or "All Day"; for one from an
    /// earlier day, "Until 1:00 AM" on the day it ends and "All Day" on one it covers. With the
    /// day, "Tue 12 Nov, 9:30 AM", "Tue 12 Nov, until 1:00 AM" or "Tue 12 Nov".
    public func startTime(on day: LocalDate, showsDay: Bool) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        let named = max(firstDay, day).date(in: .current, hour: 12)
            .formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated))
        if isAllDay || (firstDay < day && lastDay > day) { return showsDay ? named : "All Day" }
        if firstDay < day {
            let ends = end.formatted(time)
            return showsDay ? "\(named), until \(ends)" : "Until \(ends)"
        }
        return showsDay ? "\(named), \(start.formatted(time))" : start.formatted(time)
    }
}

public enum AgendaEvents {
    /// How far ahead events are read, in days.
    public static let daysAhead = 400

    /// The events on `stop`, at `now` on `today`: those with a day in it from today on, from
    /// calendars that reach it, leaving out timed events that have ended, unless `showsPast` and
    /// the stop is Today. All-day events come first on each day, then the rest by their start,
    /// then by title.
    public static func events(
        _ events: [CalendarEvent], on stop: TimelineStop, today: LocalDate, now: Date, showsPast: Bool = false
    ) -> [CalendarEvent] {
        let shown = events.filter { event in
            guard reaches(event.reach, stop), !event.isPast(at: now) || (showsPast && stop.kind == .today) else { return false }
            let from = max(event.firstDay, today)
            guard from <= event.lastDay else { return false }
            switch stop.kind {
            case .today: return from <= stop.first
            case .later: return event.lastDay >= stop.first
            default: return from <= (stop.last ?? stop.first) && event.lastDay >= stop.first
            }
        }
        return inOrder(shown, from: today)
    }

    /// `events` by the day each starts on, or `first` for one that started before, then those that
    /// last all day, then the rest by their start, then by title.
    private static func inOrder(_ events: [CalendarEvent], from first: LocalDate) -> [CalendarEvent] {
        events.sorted { a, b in
            let (dayA, dayB) = (max(a.firstDay, first), max(b.firstDay, first))
            if dayA != dayB { return dayA < dayB }
            if a.isAllDay != b.isAllDay { return a.isAllDay }
            if a.start != b.start { return a.start < b.start }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// `events`, those on `stop` in its order, under the days they're listed on: each once, on its
    /// first day, or the stop's first from today on when it started before. A day with none is left
    /// out.
    public static func byDay(_ events: [CalendarEvent], on stop: TimelineStop, today: LocalDate) -> [(day: LocalDate, events: [CalendarEvent])] {
        byDay(events, from: max(stop.first, today))
    }

    private static func byDay(_ events: [CalendarEvent], from first: LocalDate) -> [(day: LocalDate, events: [CalendarEvent])] {
        events.reduce(into: []) { days, event in
            let day = max(event.firstDay, first)
            if days.last?.day == day {
                days[days.count - 1].events.append(event)
            } else {
                days.append((day, [event]))
            }
        }
    }

    /// The events on the days of `run`, those that are over too, from calendars that aren't off.
    /// They're in order of the days they're listed on, as `byDay(_:on:)` has them, the ones that
    /// last all day first on each, then the rest by their start, then by title.
    public static func events(_ events: [CalendarEvent], on run: DayRun) -> [CalendarEvent] {
        inOrder(events.filter { $0.reach != .off && $0.firstDay <= run.last && $0.lastDay >= run.first }, from: run.first)
    }

    /// `events`, those on `run` in their order, under the days they're listed on: each once, on its
    /// first day, or the run's when it started before. A day with none is left out.
    public static func byDay(_ events: [CalendarEvent], on run: DayRun) -> [(day: LocalDate, events: [CalendarEvent])] {
        byDay(events, from: run.first)
    }

    /// The events from calendars shown always in the `days` days from today, for the weekly review,
    /// each once, under the stop `Timeline.stop(for:in:)` gives the day it starts on, or today. A
    /// stop with none is left out.
    public static func ahead(
        _ stops: [TimelineStop], _ events: [CalendarEvent], today: LocalDate, now: Date, days: Int = Timeline.reviewDays
    ) -> [(stop: TimelineStop, events: [CalendarEvent])] {
        let end = today.adding(days: days)
        let near = Dictionary(grouping: events.filter { $0.reach == .always && $0.firstDay < end }) {
            Timeline.stop(for: max($0.firstDay, today), in: stops)
        }
        return stops.compactMap { stop in
            let shown = Self.events(near[stop] ?? [], on: stop, today: today, now: now)
            return shown.isEmpty ? nil : (stop, shown)
        }
    }

    /// How many of a stop's events show before the rest are folded away.
    public static let shownFirst = 5

    /// The fewest events folded away: when fewer would be, they all show.
    public static let fewestFolded = 3

    /// The ID of the line naming `day` among `stop`'s events, as a row of the list: the same each
    /// time for the same stop and day.
    public static func dayLineID(for stop: TimelineStop, day: LocalDate) -> UUID {
        UUID(hashing: "day line \(stop.id) \(day)")
    }

    /// Whether some of `events` are hidden while not every stop's show, and so whether Show All
    /// and Show Less apply to them.
    public static func folds<Event>(_ events: [Event], isOver: (Event) -> Bool = { _ in false }) -> Bool {
        folded(events, isOpenedOut: false, isOver: isOver).hidden > 0
    }

    /// `events` as a stop shows them, and how many of them are hidden: the first `shownFirst` of
    /// those not `isOver`, so Today's start from now. All of them show when every stop's are
    /// shown (`isOpenedOut`), or when fewer than `fewestFolded` would be hidden.
    public static func folded<Event>(
        _ events: [Event], isOpenedOut: Bool, isOver: (Event) -> Bool = { _ in false }
    ) -> (shown: [Event], hidden: Int) {
        guard !isOpenedOut else { return (events, 0) }
        let shown = Array(events.filter { !isOver($0) }.prefix(shownFirst))
        let hidden = events.count - shown.count
        return hidden >= fewestFolded ? (shown, hidden) : (events, 0)
    }

    /// When the next of `events` that hasn't ended by `now` ends, if one is timed.
    public static func nextEnd(of events: [CalendarEvent], after now: Date) -> Date? {
        events.filter { !$0.isAllDay && $0.end > now }.map(\.end).min()
    }

    /// The series that an event's identifier from its calendar belongs to: the identifier without
    /// the `/RID=` and number that a changed occurrence of a repeating event has, or the `_R` and
    /// date that Google Calendar adds to the part of a series split off from the rest.
    public static func seriesID(_ externalID: String) -> String {
        externalID
            .replacing(/\/RID=.*$/, with: "")
            .replacing(/_R\d{8}T\d{6}Z?(?=@|$)/, with: "")
    }

    /// Whether `item` is linked to the series `seriesID`.
    public static func isLinked(_ item: Item, to seriesID: String) -> Bool {
        guard let linked = item.calendarEventID, !seriesID.isEmpty else { return false }
        return Self.seriesID(linked) == Self.seriesID(seriesID)
    }

    /// The open note or task in Reference, not in the Trash, linked to the event's series; or, with none, one
    /// linked to another series that has the event's title, since a series can be started again
    /// under a new identifier when part of it is changed. Of several, the first made, whatever
    /// order `items` are in.
    public static func linkedNote(for event: CalendarEvent, in items: [Item]) -> Item? {
        guard !event.seriesID.isEmpty else { return nil }
        let linked = items.filter { $0.calendarEventID != nil && $0.bucket == .reference && $0.status == .open && !$0.isTrashed }
        if let note = first(linked.filter { isLinked($0, to: event.seriesID) }) { return note }
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return first(
            linked.filter { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(title) == .orderedSame })
    }

    /// The first made of `items`, by its ID when two were made at once.
    private static func first(_ items: [Item]) -> Item? {
        items.min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    /// The note linked to the event's series, as `context` has it; or, with none, a new one made
    /// for it, as `newMeetingNote` makes it, with the undo that takes it away again.
    @MainActor
    public static func note(for event: CalendarEvent, in context: ModelContext, at now: Date = .now) -> (note: Item, undo: Clarifier.Undo?) {
        let reference = Bucket.reference.rawValue
        let notes =
            (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.bucketRaw == reference && $0.calendarEventID != nil }))) ?? []
        if let note = linkedNote(for: event, in: notes) { return (note, nil) }
        let made = newMeetingNote(for: event, in: context, at: now)
        return (made.note, made.undo)
    }

    /// The note linked to the event when it has things still to raise: the meeting whose things
    /// to raise go with the event.
    public static func meeting(for event: CalendarEvent, in items: [Item], today: LocalDate) -> Item? {
        linkedNote(for: event, in: items).flatMap { thingsToRaise(at: $0, today: today) == 0 ? nil : $0 }
    }

    /// How many things there are to raise at `meeting`: what's still to be raised in its To Raise
    /// list.
    public static func thingsToRaise(at meeting: Item, today: LocalDate) -> Int {
        ToRaise.stillToRaise(at: meeting, today: today)
    }

    /// What an event's series can be linked to: the open notes and tasks in Reference, not in the
    /// Trash, by title.
    public static func meetingNotes(in items: [Item]) -> [Item] {
        items.filter { $0.bucket == .reference && $0.status == .open && !$0.isTrashed }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The repeating events' series, each once as its first occurrence in `events`, by title.
    public static func series(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var seen: Set<String> = []
        return events.sorted { $0.start < $1.start }
            .filter { $0.isRecurring && !$0.seriesID.isEmpty && seen.insert($0.seriesID).inserted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Links `note` to the series `seriesID`, taking the link off any other item, or with nil
    /// unlinks the series. Linked, the note is a meeting, and what was under it comes out from
    /// under it (`NoteTree`). Nil when nothing changes.
    @MainActor
    public static func link(_ note: Item?, to seriesID: String, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        guard !seriesID.isEmpty else { return nil }
        let others = linked(to: seriesID, in: context).filter { $0.id != note?.id }
        let changing = [note].compactMap(\.self) + others
        let undo = Clarifier.Undo(changing, title: note?.title ?? others.first?.title ?? "")
        let before = changing.map(\.modifiedAt)
        for other in others { other.setCalendarEvent(nil, at: now) }
        note?.setCalendarEvent(seriesID, at: now)
        if let note { NoteTree.settle([note], at: now) }
        return changing.map(\.modifiedAt) == before ? nil : undo
    }

    /// The ID of the note made for the series `seriesID`: the same on every device, so two
    /// devices that each make one make the same record.
    public static func noteID(for seriesID: String) -> UUID {
        UUID(hashing: "note for event \(seriesID)")
    }

    /// Makes a note in Reference named like the event and linked to its series, taking the link
    /// off any other item. It takes the series' `noteID`, unless another item already has it.
    @MainActor
    public static func newMeetingNote(for event: CalendarEvent, in context: ModelContext, at now: Date = .now) -> (
        note: Item, undo: Clarifier.Undo
    ) {
        let others = event.seriesID.isEmpty ? [] : linked(to: event.seriesID, in: context)
        let note = NewRecord.item(in: .reference, in: context)
        if !event.seriesID.isEmpty {
            let id = noteID(for: event.seriesID)
            if (try? context.fetchCount(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id }))) == 0 { note.id = id }
        }
        let undo = Clarifier.Undo([note] + others, made: [note.recordID], title: event.title)
        for other in others { other.setCalendarEvent(nil, at: now) }
        note.title = event.title
        note.calendarEventID = event.seriesID.isEmpty ? nil : event.seriesID
        return (note, undo)
    }

    /// Raises `items` at the item linked to `event`'s series, as one decision: making it first,
    /// as `newMeetingNote` does, when there's none. Nil for an event its calendar doesn't identify,
    /// or when there's nothing to raise.
    @MainActor
    public static func raise(_ items: [Item], at event: CalendarEvent, in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        guard !event.seriesID.isEmpty, !items.isEmpty else { return nil }
        let found = note(for: event, in: context, at: now)
        guard let raised = Raisings.add(items, at: found.note, in: context, at: now) else { return found.undo }
        guard let made = found.undo else { return raised }
        return Clarifier.Undo(before: made.before + raised.before, made: made.made + raised.made, title: made.title)
    }

    @MainActor
    private static func linked(to seriesID: String, in context: ModelContext) -> [Item] {
        let items = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.calendarEventID != nil }))) ?? []
        return items.filter { isLinked($0, to: seriesID) }
    }

    private static func reaches(_ reach: CalendarReach, _ stop: TimelineStop) -> Bool {
        switch reach {
        case .always: true
        case .thisWeek: [.today, .day, .thisWeek, .nextWeek].contains(stop.kind)
        case .off: false
        }
    }
}

extension AgendaEvents {
    /// The heading over a list's calendar events.
    public static let heading = "Calendar"

    /// The button at the end of the calendar's heading: Show Less while every event shows, or
    /// Show All with how many there are.
    public static func showAllTitle(of count: Int, isOpenedOut: Bool) -> String {
        isOpenedOut ? "Show Less" : "Show All \(count)"
    }
}
