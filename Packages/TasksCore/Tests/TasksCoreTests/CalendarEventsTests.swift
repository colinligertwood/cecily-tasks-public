import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Which of Agenda's stops a calendar's events are on, in what order, and which meeting an event
/// is matched to.
struct CalendarEventsTests {
    /// A Monday.
    static let today = LocalDate(2026, 10, 26)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    /// Monday at 11:00.
    static let now = today.date(in: calendar, hour: 11)

    static func event(
        _ title: String, day: Int, hour: Int? = nil, hours: Int = 1, days: Int = 1, reach: CalendarReach = .always
    ) -> CalendarEvent {
        let first = today.adding(days: day)
        let start = first.date(in: calendar, hour: hour ?? 0)
        let end = hour == nil ? first.adding(days: days).date(in: calendar) : start.addingTimeInterval(Double(hours) * 3600)
        return CalendarEvent(
            id: title, title: title, start: start, end: end, isAllDay: hour == nil, calendarID: "home", reach: reach, in: calendar)
    }

    /// The widest layout from Monday 26 October: Today, This Week, Tuesday to Sunday, Next Week (2
    /// to 8 November), the whole of November, then a month at a time.
    static let stops = Timeline.layouts(today: today, weekStart: 2).last ?? []

    static func stop(_ kind: TimelineStop.Kind, first: Int = 0) -> TimelineStop {
        stops.first { $0.kind == kind && $0.first == today.adding(days: first) }!
    }

    func titles(on stop: TimelineStop, _ events: [CalendarEvent]) -> [String] {
        AgendaEvents.events(events, on: stop, today: Self.today, now: Self.now).map(\.title)
    }

    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let event: CalendarEvent
        /// The stops it's on, of Today, Tuesday to Sunday (days 1 to 6), Next Week, November and
        /// December.
        let on: [String]
        var testDescription: String { name }
    }

    static let named: [(String, TimelineStop)] =
        [("today", stop(.today))] + (1...6).map { ("day\($0)", stop(.day, first: $0)) }
        + [("nextWeek", stop(.nextWeek, first: 7)), ("november", stop(.month, first: 6)), ("december", stop(.month, first: 36))]

    static let cases: [Case] = [
        Case(name: "an appointment later today", event: event("Dentist", day: 0, hour: 15), on: ["today"]),
        Case(name: "a meeting that's over", event: event("Stand-up", day: 0, hour: 9), on: []),
        Case(name: "an all-day event today, at any hour", event: event("Bin day", day: 0), on: ["today"]),
        Case(name: "a work meeting on Wednesday", event: event("Planning", day: 2, hour: 10, reach: .thisWeek), on: ["day2"]),
        Case(name: "a work meeting next week", event: event("Planning", day: 8, hour: 10, reach: .thisWeek), on: ["nextWeek"]),
        Case(name: "a doctor's appointment next week", event: event("Doctor", day: 8, hour: 9), on: ["nextWeek", "november"]),
        Case(name: "a birthday in December", event: event("Mum's birthday", day: 40), on: ["december"]),
        Case(name: "leave from yesterday to Wednesday", event: event("Leave", day: -1, days: 4), on: ["today", "day1", "day2"]),
        Case(name: "a trip across the month's end", event: event("Trip", day: 34, days: 4), on: ["november", "december"]),
        Case(name: "a calendar that's off", event: event("Hidden", day: 1, hour: 9, reach: .off), on: []),
        Case(name: "a late meeting that ends at midnight", event: event("Late", day: 3, hour: 22, hours: 2), on: ["day3"]),
    ]

    @Test(arguments: cases)
    func eachEventIsOnTheStopsItReaches(_ example: Case) {
        let on = Self.named.filter { !titles(on: $0.1, [example.event]).isEmpty }.map(\.0)
        #expect(on == example.on)
    }

    @Test func allDayEventsComeFirstThenByStart() {
        let events = [
            Self.event("Lunch", day: 1, hour: 12), Self.event("Call", day: 1, hour: 9), Self.event("Birthday", day: 1),
            Self.event("Bins", day: 2),
        ]
        #expect(titles(on: Self.stop(.day, first: 1), events) == ["Birthday", "Call", "Lunch"])
        let thisWeek = Timeline.layouts(today: Self.today, weekStart: 2)[0].first { $0.kind == .thisWeek }!
        #expect(titles(on: thisWeek, events) == ["Birthday", "Call", "Lunch", "Bins"])
    }

    @Test func laterHasWhatsAfterTheLastStop() {
        let narrow = Timeline.layouts(today: Self.today, weekStart: 2)[0]
        let later = narrow.last!
        #expect(titles(on: later, [Self.event("Wedding", day: 200), Self.event("Doctor", day: 8, hour: 9)]) == ["Wedding"])
        #expect(titles(on: later, [Self.event("Conference", day: 200, reach: .thisWeek)]).isEmpty)
    }

    @Test func theReviewSeesFourWeeksOfCalendarsShownAlways() {
        let events = [
            Self.event("Doctor", day: 8, hour: 9), Self.event("Planning", day: 2, hour: 10, reach: .thisWeek),
            Self.event("Birthday", day: 40),
        ]
        let ahead = AgendaEvents.ahead(Self.stops, events, today: Self.today, now: Self.now)
        #expect(ahead.map(\.stop) == [Self.stop(.nextWeek, first: 7)] && ahead.flatMap(\.events).map(\.title) == ["Doctor"])
    }

    // MARK: Meetings

    static func meeting(_ title: String, series: String, day: Int = 0, recurring: Bool = true) -> CalendarEvent {
        let start = today.adding(days: day).date(in: calendar, hour: 15)
        return CalendarEvent(
            id: "\(series)-\(day)", title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: false, calendarID: "work",
            reach: .always, seriesID: series, isRecurring: recurring, in: calendar)
    }

    @MainActor final class Notes {
        let context = try! ModelContext.inMemory()

        func note(_ title: String, _ bucket: Bucket = .reference, series: String? = nil, raising: [String] = []) -> Item {
            let note = Item(title: title, list: bucket)
            note.calendarEventID = series
            context.insert(note)
            for (index, title) in raising.enumerated() {
                let raised = Item(title: title, list: .action)
                raised.sortOrder = Double(index)
                context.insert(raised)
                Raisings.raise(raised, at: [note], in: context)
            }
            return note
        }

        var items: [Item] { (try? context.fetch(FetchDescriptor<Item>())) ?? [] }
    }

    @MainActor @Test func itemsDroppedOnAnEventAreRaisedAtItsNote() throws {
        let notes = Notes()
        let noor = notes.note("1:1 with Noor", series: "noor")
        let raised = notes.note("Holiday cover", .action)
        try notes.context.save()
        let undo = try #require(AgendaEvents.raise([raised], at: Self.meeting("1:1 with Noor", series: "noor"), in: notes.context))
        #expect(raised.parent == nil && raised.list == .action && raised.meetingsToRaiseAt.map(\.id) == [noor.id])
        try notes.context.save()
        Clarifier.undo(undo, in: notes.context)
        try notes.context.save()
        #expect(raised.meetingsToRaiseAt.isEmpty)
    }

    @MainActor @Test func itemsDroppedOnAnEventWithNoNoteMakeOne() throws {
        let notes = Notes()
        let raised = notes.note("Holiday cover", .action)
        try notes.context.save()
        let undo = try #require(AgendaEvents.raise([raised], at: Self.meeting("1:1 with Noor", series: "noor"), in: notes.context))
        try notes.context.save()
        let note = try #require(raised.meetingsToRaiseAt.first)
        #expect(note.title == "1:1 with Noor" && note.list == .reference && note.calendarEventID == "noor")
        #expect(note.id == AgendaEvents.noteID(for: "noor"))
        Clarifier.undo(undo, in: notes.context)
        try notes.context.save()
        #expect(notes.items.map(\.title) == ["Holiday cover"] && raised.meetingsToRaiseAt.isEmpty)
    }

    @MainActor @Test func itemsDroppedOnAnEventWhoseNoteIsInTheTrashAreRaisedAtANewOne() throws {
        let notes = Notes()
        let trashed = notes.note("1:1 with Noor", series: "noor")
        trashed.trashedAt = .now
        let raised = notes.note("Holiday cover", .action)
        try notes.context.save()
        let event = Self.meeting("1:1 with Noor", series: "noor")
        #expect(AgendaEvents.linkedNote(for: event, in: notes.items) == nil)
        #expect(!AgendaEvents.meetingNotes(in: notes.items).contains { $0 === trashed })
        let undo = try #require(AgendaEvents.raise([raised], at: event, in: notes.context))
        let note = try #require(raised.meetingsToRaiseAt.first)
        #expect(note !== trashed && !note.isTrashed && note.calendarEventID == "noor" && trashed.calendarEventID == nil)
        try notes.context.save()
        Clarifier.undo(undo, in: notes.context)
        try notes.context.save()
        #expect(raised.meetingsToRaiseAt.isEmpty && trashed.calendarEventID == "noor")
    }

    @MainActor @Test func anEventItsCalendarDoesntIdentifyTakesNoItems() throws {
        let notes = Notes()
        let raised = notes.note("Holiday cover", .action)
        #expect(AgendaEvents.raise([raised], at: Self.meeting("Lunch", series: ""), in: notes.context) == nil)
        #expect(raised.meetingsToRaiseAt.isEmpty && notes.items.count == 1)
    }

    @MainActor @Test func onlyAnItemWithSubtasksTakesThem() throws {
        let notes = Notes()
        let linked = notes.note("1:1 with Noor", series: "noor")
        let plain = notes.note("Router")
        let task = notes.note("Kitchen", .action)
        let measure = Item(title: "Measure", list: .action)
        notes.context.insert(measure)
        measure.parent = task
        let done = notes.note("Old 1:1", series: "old")
        done.status = .done
        #expect(task.takesSubtasks && !linked.takesSubtasks && !plain.takesSubtasks && !done.takesSubtasks)
        try notes.context.save()
        #expect(Capture.openProjects(in: notes.context).map(\.title) == ["Kitchen"])
    }

    @MainActor @Test func anEventIsMatchedToTheMeetingNoteLinkedToItsSeries() throws {
        let notes = Notes()
        let noor = notes.note("1:1 with Noor", series: "noor", raising: ["Training budget", "On-call rota"])
        _ = notes.note("Product monthly", series: "product")
        _ = notes.note("Team lunch", .action, series: "lunch", raising: ["Book a table"])
        _ = notes.note("1:1 with Sam", raising: ["Holiday cover"])
        func match(_ title: String, _ series: String) -> Item? {
            AgendaEvents.meeting(for: Self.meeting(title, series: series), in: notes.items, today: LocalDate(2026, 11, 9))
        }

        #expect(match("1:1 with Noor", "noor") === noor)
        #expect(match("Noor / Alex", "noor") === noor, "the event renamed")
        noor.title = "Noor"
        #expect(match("1:1 with Noor", "noor") === noor, "the note renamed")
        #expect(AgendaEvents.thingsToRaise(at: noor, today: LocalDate(2026, 11, 9)) == 2)
        #expect(match("Product monthly", "product") == nil, "nothing to raise")
        #expect(AgendaEvents.linkedNote(for: Self.meeting("Product monthly", series: "product"), in: notes.items)?.title == "Product monthly")
        #expect(match("Team lunch", "lunch") == nil, "not in Reference")
        #expect(match("1:1 with Sam", "sam") == nil, "named alike but not linked")
        #expect(match("", "") == nil, "a calendar with no series")
        for raised in notes.items where ["Training budget", "On-call rota"].contains(raised.title) { raised.markDone() }
        #expect(match("1:1 with Noor", "noor") == nil, "everything raised")
    }

    @MainActor @Test func linkingANoteTakesTheLinkOffAnyOtherAndCanBeUndone() throws {
        let notes = Notes()
        let old = notes.note("Noor", series: "noor")
        let new = notes.note("1:1 with Noor")
        let undo = try #require(AgendaEvents.link(new, to: "noor", in: notes.context))
        #expect(new.calendarEventID == "noor" && old.calendarEventID == nil)
        #expect(AgendaEvents.link(new, to: "noor", in: notes.context) == nil, "already linked")
        #expect(Clarifier.undo(undo, in: notes.context))
        #expect(new.calendarEventID == nil && old.calendarEventID == "noor")

        _ = try #require(AgendaEvents.link(nil, to: "noor", in: notes.context))
        #expect(notes.items.allSatisfy { $0.calendarEventID == nil })
    }

    @MainActor @Test func aNewMeetingNoteIsNamedLikeTheEventAndLinkedToIt() throws {
        let notes = Notes()
        let old = notes.note("Noor", series: "noor")
        let made = AgendaEvents.newMeetingNote(for: Self.meeting("1:1 with Noor", series: "noor"), in: notes.context)
        #expect(made.note.title == "1:1 with Noor" && made.note.kind == .note && made.note.bucket == .reference)
        #expect(made.note.calendarEventID == "noor" && old.calendarEventID == nil)
        #expect(Clarifier.undo(made.undo, in: notes.context))
        #expect(notes.items.map(\.title) == ["Noor"] && old.calendarEventID == "noor")
    }

    @Test(arguments: [
        ("7q2kd9vbm3xa0rf5tl8ehc4wun_R20260302T150000@google.com/RID=794502000", "7q2kd9vbm3xa0rf5tl8ehc4wun@google.com"),
        ("7q2kd9vbm3xa0rf5tl8ehc4wun@google.com/RID=794588400", "7q2kd9vbm3xa0rf5tl8ehc4wun@google.com"),
        ("4nfj1pz6ow8cq0yd3mrb9ts5ke_R20240109T170000@google.com", "4nfj1pz6ow8cq0yd3mrb9ts5ke@google.com"),
        ("4nfj1pz6ow8cq0yd3mrb9ts5ke_R20240109T170000Z@google.com", "4nfj1pz6ow8cq0yd3mrb9ts5ke@google.com"),
        ("hb3xw7ge2ka9vm0qr6dn1tl4so@google.com", "hb3xw7ge2ka9vm0qr6dn1tl4so@google.com"),
        ("C4E1F2A0-7B3D-4E55-9A61-2F0C8D9E1B23", "C4E1F2A0-7B3D-4E55-9A61-2F0C8D9E1B23"),
        ("budget_Review@example.com", "budget_Review@example.com"),
        ("", ""),
    ])
    func aChangedOrSplitOccurrenceIsInItsSeries(external: String, series: String) {
        #expect(AgendaEvents.seriesID(external) == series)
    }

    @MainActor @Test func aNoteLinkedToAChangedOccurrenceIsTheSeriesNote() throws {
        let notes = Notes()
        let note = notes.note("Morning Check-in", series: "7q2kd_R20260302T150000@google.com/RID=794502000")
        let event = Self.meeting("Morning Check-in", series: "7q2kd@google.com")
        #expect(AgendaEvents.linkedNote(for: event, in: notes.items) === note)
        _ = try #require(AgendaEvents.link(nil, to: event.seriesID, in: notes.context))
        #expect(note.calendarEventID == nil)
    }

    @MainActor @Test func aSeriesStartedAgainFindsItsNoteByTitle() {
        let notes = Notes()
        let note = notes.note("Jordan / Alex", series: "4nfj1@google.com")
        _ = notes.note("Jordan / Alex")
        #expect(AgendaEvents.linkedNote(for: Self.meeting(" jordan / alex", series: "hb3xw@google.com"), in: notes.items) === note)
        #expect(AgendaEvents.linkedNote(for: Self.meeting("Jordan and Alex", series: "hb3xw@google.com"), in: notes.items) == nil)
    }

    @MainActor @Test func aNoteLinkedToTheSeriesComesBeforeOneWithItsTitle() {
        let notes = Notes()
        _ = notes.note("Stand-up", series: "old@google.com")
        let linked = notes.note("Team stand-up", series: "new@google.com")
        #expect(AgendaEvents.linkedNote(for: Self.meeting("Stand-up", series: "new@google.com"), in: notes.items) === linked)
    }

    @MainActor @Test func ofTwoNotesLinkedToASeriesTheFirstMadeIsItsNote() throws {
        let notes = Notes()
        let first = notes.note("Stand-up", series: "standup")
        first.createdAt = Self.today.date(in: .current, hour: 9)
        let second = notes.note("Stand-up notes", series: "standup")
        second.createdAt = Self.today.date(in: .current, hour: 10)
        let event = Self.meeting("Stand-up", series: "standup")
        #expect(AgendaEvents.linkedNote(for: event, in: [first, second]) === first)
        #expect(AgendaEvents.linkedNote(for: event, in: [second, first]) === first)
    }

    @MainActor @Test func anEventsNoteIsTheOneLinkedToItOrANewOne() throws {
        let notes = Notes()
        let event = Self.meeting("1:1 with Noor", series: "noor")
        let made = AgendaEvents.note(for: event, in: notes.context)
        #expect(made.undo != nil && made.note.calendarEventID == "noor")
        try notes.context.save()
        let again = AgendaEvents.note(for: event, in: ModelContext(notes.context.container))
        #expect(again.undo == nil && again.note.id == made.note.id, "the linked note, not a second one")
        #expect(notes.items.count == 1)
    }

    @MainActor @Test func aNewMeetingNoteGetsANewIDWhenAnotherItemHasItsSeriesNoteID() throws {
        let notes = Notes()
        let first = AgendaEvents.newMeetingNote(for: Self.meeting("1:1 with Noor", series: "noor"), in: notes.context)
        _ = try #require(AgendaEvents.link(nil, to: "noor", in: notes.context))
        Clarifier.file(first.note, ClarifyOutcome(.trash), today: Self.today)
        let second = AgendaEvents.newMeetingNote(for: Self.meeting("1:1 with Noor", series: "noor"), in: notes.context)
        #expect(second.note.id != first.note.id && second.note.calendarEventID == "noor")
        #expect(first.note.isTrashed && first.note.calendarEventID == nil)
    }

    @Test func eachRepeatingSeriesIsOfferedOnceByTitle() {
        let events = [
            Self.meeting("Stand-up", series: "standup", day: 1), Self.meeting("Stand-up", series: "standup", day: 0),
            Self.meeting("1:1 with Noor", series: "noor", day: 3), Self.meeting("Dentist", series: "dentist", recurring: false),
            Self.meeting("No series", series: ""),
        ]
        let series = AgendaEvents.series(events)
        #expect(series.map(\.title) == ["1:1 with Noor", "Stand-up"])
        #expect(series.last?.id == "standup-0", "its first occurrence")
    }

    @Test func aStopsEventsAreUnderTheirDaysEachOnce() {
        let events = [
            Self.event("Dinner", day: 9, hour: 18), Self.event("Conference", day: 8, days: 3), Self.event("Trip", day: 5, days: 4),
            Self.event("Lunch", day: 8, hour: 12), Self.event("Stand-up", day: 7, hour: 9), Self.event("Dentist", day: 14, hour: 9),
        ]
        func days(_ stop: TimelineStop, today: LocalDate) -> [String] {
            let shown = AgendaEvents.events(events, on: stop, today: today, now: today.date(in: Self.calendar))
            return AgendaEvents.byDay(shown, on: stop, today: today).map { day, events in
                "\(day.day): \(events.map(\.title).joined(separator: ", "))"
            }
        }
        let nextWeek = Self.stop(.nextWeek, first: 7)
        #expect(days(nextWeek, today: Self.today) == ["2: Trip, Stand-up", "3: Conference, Lunch", "4: Dinner"])
        let week = TimelineStop(kind: .thisWeek, first: nextWeek.first, last: nextWeek.last)
        #expect(days(week, today: Self.today.adding(days: 9)) == ["4: Conference, Dinner"], "from today on")
        #expect(days(Self.stop(.month, first: 36), today: Self.today) == [])
    }

    @Test func aRunOfDaysHasEveryEventOnThemOnce() {
        let events = [
            Self.event("Lunch", day: 1, hour: 12), Self.event("Trip", day: -3, days: 5), Self.event("Stand-up", day: 0, hour: 9),
            Self.event("Review", day: -1, hour: 9), Self.event("Birthday", day: 1), Self.event("Call", day: 1, hour: 9, reach: .thisWeek),
            Self.event("Hidden", day: 1, hour: 9, reach: .off), Self.event("Dinner", day: 2, hour: 18),
        ]
        func days(_ first: Int, _ last: Int) -> [String] {
            let run = DayRun(from: Self.today.adding(days: first), to: Self.today.adding(days: last))
            return AgendaEvents.byDay(AgendaEvents.events(events, on: run), on: run).map { day, events in
                "\(day.day): \(events.map(\.title).joined(separator: ", "))"
            }
        }
        #expect(days(0, 1) == ["26: Trip, Stand-up", "27: Birthday, Call, Lunch"], "one that's over is there, and a trip only on the first day")
        #expect(days(-1, -1) == ["25: Trip, Review"], "a day that's passed has its events")
        #expect(days(1, 2) == ["27: Trip, Birthday, Call, Lunch", "28: Dinner"])
        #expect(days(3, 9).isEmpty)
    }

    @Test func todayShowsTheDaysEventsThatAreOverWhenAsked() {
        let events = [
            Self.event("Yesterday's review", day: -1, hour: 9), Self.event("Stand-up", day: 0, hour: 9), Self.event("Dentist", day: 0, hour: 15),
        ]
        let today = Self.stop(.today)
        #expect(AgendaEvents.events(events, on: today, today: Self.today, now: Self.now, showsPast: true).map(\.title) == ["Stand-up", "Dentist"])
        #expect(AgendaEvents.events(events, on: today, today: Self.today, now: Self.now).map(\.title) == ["Dentist"])
        #expect(events[1].isPast(at: Self.now))
        #expect(!events[2].isPast(at: Self.now))
        #expect(!Self.event("Bin day", day: 0).isPast(at: Self.now), "an all-day event lasts its day")
    }

    /// Events numbered from 0, those of them that are over, whether the list is opened out, which
    /// are shown, and how many are hidden.
    @Test(
        arguments: [
            (0, [], false, [], 0), (5, [], false, Array(0..<5), 0), (7, [], false, Array(0..<7), 0), (8, [], false, Array(0..<5), 3),
            (20, [], false, Array(0..<5), 15), (20, [], true, Array(0..<20), 0), (8, Array(0..<4), false, Array(4..<8), 4),
            (8, Array(0..<2), false, Array(2..<7), 3), (12, Array(0..<3), false, Array(3..<8), 7), (7, Array(0..<7), false, [], 7),
            (12, Array(0..<3), true, Array(0..<12), 0), (9, [1, 3, 4], false, [0, 2, 5, 6, 7], 4), (6, [0], false, Array(0..<6), 0),
        ] as [(Int, [Int], Bool, [Int], Int)])
    func eventsShowTheFirstFiveNotOverAndHideTheRest(count: Int, over: [Int], isOpenedOut: Bool, shown: [Int], hidden: Int) {
        let folded = AgendaEvents.folded(Array(0..<count), isOpenedOut: isOpenedOut) { over.contains($0) }
        #expect(folded.shown == shown)
        #expect(folded.hidden == hidden)
    }

    /// Events numbered from 0, those of them that are over, and whether some are hidden.
    @Test(
        arguments: [
            (0, [], false), (7, [], false), (8, [], true), (7, Array(0..<3), true), (6, [0], false), (8, Array(0..<8), true),
        ] as [(Int, [Int], Bool)])
    func eventsFoldWhenThreeOrMoreWouldBeHidden(count: Int, over: [Int], folds: Bool) {
        #expect(AgendaEvents.folds(Array(0..<count)) { over.contains($0) } == folds)
    }

    @Test func theNextEndIsTheSoonestTimedEventStillOn() {
        let events = [
            Self.event("Stand-up", day: 0, hour: 9), Self.event("Bin day", day: 0), Self.event("Dentist", day: 0, hour: 15),
            Self.event("Lunch", day: 0, hour: 12, hours: 2),
        ]
        #expect(AgendaEvents.nextEnd(of: events, after: Self.now) == Self.today.date(in: Self.calendar, hour: 14))
        #expect(AgendaEvents.nextEnd(of: [Self.event("Bin day", day: 0)], after: Self.now) == nil)
    }

    /// Timed events by when they start and end, in minutes from a day's midnight, and whether they're
    /// shown as all-day ones.
    @Test(
        arguments: [
            (0, 1440, true), (0, 1439, true), (0, 2880, true), (0, 1438, false), (1, 1440, false), (0, 1500, false), (540, 1020, false),
            (0, 0, false),
        ] as [(Int, Int, Bool)])
    func aTimedEventFromMidnightToMidnightIsAllDay(start: Int, end: Int, isAllDay: Bool) {
        let midnight = Self.today.date(in: Self.calendar)
        let event = CalendarEvent(
            id: "Conference", title: "Conference", start: midnight.addingTimeInterval(Double(start) * 60),
            end: midnight.addingTimeInterval(Double(end) * 60), isAllDay: false, calendarID: "home", reach: .always, in: Self.calendar)
        #expect(event.isAllDay == isAllDay)
    }

    @Test func aRowOfOneLineSaysWhenItsEventStarts() {
        let time = { (event: CalendarEvent, end: Bool) in (end ? event.end : event.start).formatted(date: .omitted, time: .shortened) }
        let named = { (day: Int) in
            Self.today.adding(days: day).date(in: .current, hour: 12)
                .formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated))
        }
        let (day, next) = (Self.today.adding(days: 1), Self.today.adding(days: 2))
        let doctor = Self.event("Doctor", day: 1, hour: 9)
        #expect(doctor.startTime(on: day, showsDay: false) == time(doctor, false))
        #expect(doctor.startTime(on: Self.today, showsDay: true) == "\(named(1)), \(time(doctor, false))", "its own day, not the stop's first")
        let trip = Self.event("Trip", day: 0, days: 3)
        #expect(trip.startTime(on: day, showsDay: false) == "All Day")
        #expect(trip.startTime(on: day, showsDay: true) == named(1))
        let night = Self.event("Night shift", day: 1, hour: 22, hours: 8)
        #expect(night.startTime(on: next, showsDay: false) == "Until \(time(night, true))")
        #expect(night.startTime(on: next, showsDay: true) == "\(named(2)), until \(time(night, true))")
        let long = Self.event("Hackathon", day: 0, hour: 18, hours: 48)
        #expect(long.startTime(on: day, showsDay: false) == "All Day")
    }
}
