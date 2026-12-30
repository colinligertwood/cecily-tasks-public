import EventKit
import SwiftUI
import TasksCore

/// The device's calendars and their events, read with EventKit. On the Mac it's always on, and
/// each calendar is shown or not: it reads them once it's allowed to, which the main window asks for,
/// and never while the app's tests run. On the iPhone it's off until it's turned on in Settings, which
/// asks for access to the calendars, and each calendar is shown so far ahead. What's chosen is kept
/// on the device, since a calendar's identifier is the device's own. It reads the events again when
/// the calendars change and when `reload()` or `refresh()` is called.
@MainActor @Observable
final class CalendarFeed {
    static let shared = CalendarFeed()

    enum Access {
        case notAsked, granted, refused
    }

    struct CalendarInfo: Identifiable {
        let id: String
        let title: String
        /// The account it's in: iCloud, Google, Exchange and so on.
        let account: String
        let color: Color
        let reach: CalendarReach
    }

    private(set) var isOn: Bool
    /// How often, in minutes, the calendars' accounts are asked for what's changed while the app
    /// is open, as well as when it comes to the front.
    private(set) var checkMinutes: Int
    /// The intervals Settings offers, in minutes.
    static let checkIntervals = [1, 5, 15, 30]
    private(set) var access: Access
    /// Every calendar, by account and then by title.
    private(set) var calendars: [CalendarInfo] = []
    /// The events of the calendars that are shown, to `AgendaEvents.daysAhead` days ahead: from
    /// yesterday on the iPhone, and on the Mac from last month, with those asked for on other days
    /// (`read(_:)`, `keep(_:for:)`).
    private(set) var events: [CalendarEvent] = []
    /// Goes up when the people's names can be read from Contacts, so details are read again.
    var namesRevision = 0

    /// What the inspector shows of an event, read from Calendar, on the Mac.
    struct Details {
        let account: String?
        let location: String?
        let url: URL?
        /// As the calendar has them: plain text, or HTML.
        let notes: String?
        /// How it repeats: "Every Thursday".
        let repeats: String?
        let people: EventPeople
        /// The link that joins its video meeting, from its link, location or notes.
        let meetingLink: MeetingLink?
        /// For an occurrence moved from its series' usual time, that time.
        let movedFrom: Date?
        /// Whether the occurrence was changed from the rest of its series.
        let isChanged: Bool
    }

    @ObservationIgnored private let store = EKEventStore()
    /// The EventKit event of each of `events`, by its ID.
    @ObservationIgnored private(set) var eventKitEvents: [String: EKEvent] = [:]
    /// Each event's details, read the first time they're asked for, until the events are read again.
    @ObservationIgnored var detailsRead: [String: Details] = [:]
    /// Each of `events` by its selection ID.
    @ObservationIgnored private var bySelectionID: [UUID: CalendarEvent] = [:]
    /// Each calendar's reach that isn't the one it starts with, by identifier.
    @ObservationIgnored private var reaches: [String: String]
    /// Whether the system is asking for access to the calendars now.
    @ObservationIgnored private var isAsking = false
    private static let onKey = "calendar-events-on"
    private static let reachesKey = "calendar-reaches"
    private static let checkKey = "calendar-check-minutes"

    /// The runs of days asked for with `read(_:)`, and those kept for each event with a window open.
    @ObservationIgnored private var asked: [DayRun] = []
    @ObservationIgnored private var kept: [UUID: DayRun] = [:]
    /// The runs of days that were read last, besides `standing`.
    @ObservationIgnored private var elsewhere: [DayRun] = []

    private init() {
        #if os(macOS)
            isOn = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        #else
            isOn = UserDefaults.standard.bool(forKey: Self.onKey)
        #endif
        let minutes = UserDefaults.standard.integer(forKey: Self.checkKey)
        checkMinutes = Self.checkIntervals.contains(minutes) ? minutes : 1
        reaches = UserDefaults.standard.dictionary(forKey: Self.reachesKey) as? [String: String] ?? [:]
        access = Self.currentAccess()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
        #if os(iOS)
            askIfNeeded()
        #endif
    }

    #if os(iOS)
        /// Turns the events on or off, asking for access if it hasn't been asked for.
        func setOn(_ on: Bool) {
            isOn = on
            UserDefaults.standard.set(on, forKey: Self.onKey)
            reload()
            askIfNeeded()
        }
    #endif

    /// Asks for access to the calendars while the events are on and it hasn't been asked for: the
    /// first time they are, and for a copy of the app that's signed differently from the
    /// one that was allowed, which the system asks about afresh.
    func askIfNeeded() {
        guard isOn, !isAsking, Self.currentAccess() == .notAsked else { return }
        isAsking = true
        store.requestFullAccessToEvents { _, _ in
            Task { @MainActor in
                CalendarFeed.shared.isAsking = false
                CalendarFeed.shared.reload()
                #if os(macOS)
                    await CalendarFeed.shared.askForContacts()
                #endif
            }
        }
    }

    func setCheckMinutes(_ minutes: Int) {
        checkMinutes = minutes
        UserDefaults.standard.set(minutes, forKey: Self.checkKey)
    }

    func setReach(_ reach: CalendarReach, of calendarID: String) {
        reaches[calendarID] = reach == .initial ? nil : reach.rawValue
        UserDefaults.standard.set(reaches, forKey: Self.reachesKey)
        reload()
    }

    /// Asks the calendars' accounts for what's changed, which the store announces when it has it,
    /// and reads the calendars and their events again now.
    func refresh() {
        if isOn, Self.currentAccess() == .granted { store.refreshSourcesIfNecessary() }
        reload()
        #if os(iOS)
            askIfNeeded()
        #endif
    }

    /// Reads the events on `runs` too, in place of the runs asked for before, unless they've all been
    /// read.
    func read(_ runs: [DayRun]) {
        asked = runs
        reloadIfNeeded()
    }

    /// Keeps the events on `days` read, whatever else is asked for, for the event with the selection ID
    /// `id`; nil stops.
    func keep(_ days: DayRun?, for id: UUID) {
        kept[id] = days
        reloadIfNeeded()
    }

    /// The days to read besides `standing`.
    private var needed: [DayRun] { DayRun.needed(asked + kept.values, besides: Self.standing) }

    /// Reads the events again when there are days to read that weren't read last.
    private func reloadIfNeeded() {
        if !needed.allSatisfy({ run in elsewhere.contains { $0.contains(run) } }) { reload() }
    }

    /// The days whose events are always read.
    private static var standing: DayRun {
        let today = LocalDate(.now, in: .current)
        #if os(macOS)
            // The first week drawn for last month can start in the month before it.
            let first = DayRun.month(of: today).first.adding(months: -1).adding(days: -6)
        #else
            let first = today.adding(days: -1)
        #endif
        return DayRun(from: first, to: today.adding(days: AgendaEvents.daysAhead - 2))
    }

    /// Reads the calendars and their events again.
    func reload() {
        access = Self.currentAccess()
        elsewhere = needed
        eventKitEvents = [:]
        detailsRead = [:]
        bySelectionID = [:]
        guard isOn, access == .granted else {
            calendars = []
            events = []
            return
        }
        let found = store.calendars(for: .event)
        calendars = found.map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier, title: calendar.title, account: calendar.source?.title ?? "",
                color: Color(cgColor: calendar.cgColor), reach: reach(of: calendar.calendarIdentifier))
        }
        .sorted { a, b in
            a.account != b.account
                ? a.account.localizedStandardCompare(b.account) == .orderedAscending
                : a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        let shown = found.filter { reach(of: $0.calendarIdentifier) != .off }
        guard !shown.isEmpty else {
            events = []
            return
        }
        let calendar = Calendar.current
        let read = ([Self.standing] + elsewhere).flatMap { run in
            let (start, end) = (run.first.date(in: calendar), run.last.adding(days: 1).date(in: calendar))
            return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: shown))
        }
        events = read.compactMap { event in
            let calendarID = event.calendar?.calendarIdentifier ?? ""
            let made = CalendarEvent(
                id: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)", title: event.title ?? "",
                start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, calendarID: calendarID, reach: reach(of: calendarID),
                seriesID: AgendaEvents.seriesID(event.calendarItemExternalIdentifier ?? ""), isRecurring: event.hasRecurrenceRules,
                isCancelled: event.status == .canceled, in: calendar)
            // One across the ends of two of the runs is found in both.
            guard eventKitEvents[made.id] == nil else { return nil }
            eventKitEvents[made.id] = event
            bySelectionID[made.selectionID] = made
            return made
        }
    }

    /// The event whose row has the selection ID `id`.
    func event(withSelectionID id: UUID) -> CalendarEvent? {
        bySelectionID[id]
    }

    /// Whether events are read: they're on and the calendars can be read.
    var isShowing: Bool { isOn && access == .granted }

    /// Those of the events from yesterday on.
    var ahead: [CalendarEvent] {
        let first = LocalDate(.now, in: .current).adding(days: -1)
        return events.filter { $0.lastDay >= first }
    }

    /// The repeating events a meeting's note can be linked to, each once, by title.
    var series: [CalendarEvent] { AgendaEvents.series(ahead) }

    /// The title of the series with `id`, when one of its events is read.
    func title(ofSeries id: String) -> String? {
        let series = AgendaEvents.seriesID(id)
        return (ahead.first { $0.seriesID == series } ?? events.last { $0.seriesID == series })?.title
    }

    /// The colour of the calendar with `id`.
    func color(of id: String) -> Color? {
        calendars.first { $0.id == id }?.color
    }

    /// The name of the calendar with `id`.
    func name(of id: String) -> String? {
        calendars.first { $0.id == id }?.title
    }

    private func reach(of id: String) -> CalendarReach {
        let reach = reaches[id].flatMap(CalendarReach.init(rawValue:)) ?? .initial
        #if os(macOS)
            return reach == .off ? .off : .always
        #else
            return reach
        #endif
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .refused
        }
    }
}
