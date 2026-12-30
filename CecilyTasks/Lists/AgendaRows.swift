import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// What Agenda shows of the items: the rows of the days picked, and the next four weeks'.
struct AgendaRows {
    static let filter = Timeline.items

    /// The days with something on them among `items`: something to do, or to follow up.
    static func days(with items: [Item], model: AppModel) -> Set<LocalDate> {
        let placements = Timeline.placements(items, today: model.today, doneSince: model.agendaDoneSince, showsHidden: model.showsHidden)
        return Set(placements.filter { $0.item.isIn(area: model.area) }.map(\.day))
    }

    /// The days the rows are for; nil until they're worked out.
    var days: DayRun?
    /// Those days' parts, by the day that puts them there: what there is to do, and what to follow
    /// up.
    var parts: [(AgendaPart, [ListRow])] = []
    /// The next four weeks' rows, by stop, for the weekly review.
    var ahead: [TimelineStop: [ListRow]] = [:]
    /// How many things there are to raise at each event's meeting.
    var toRaise = MeetingCounts()
    /// How many of today's things to do are done, and how many there are.
    var progress = (done: 0, count: 0)

    init() {}

    init(_ items: [Item], model: AppModel, weekStart: Int) {
        let layouts = Timeline.layouts(today: model.today, weekStart: weekStart)
        let placements = Timeline.placements(items, today: model.today, doneSince: model.agendaDoneSince, showsHidden: model.showsHidden)
        let subtasks = model.subtaskRows(standsAlone: true)
        let days = model.days
        let found = Timeline.parts(on: days, placements)
        self.days = days
        parts = [(AgendaPart.toDo, found.toDo), (.followUp, found.followUp)].map { ($0.0, model.listRows($0.1, subtasks: subtasks)) }
        for week in Timeline.ahead(layouts.last ?? [], placements, today: model.today) {
            ahead[week.stop, default: []] += model.listRows(week.items, subtasks: subtasks)
        }
        let withDone = Timeline.placements(items, today: model.today, doneSince: model.day.start, showsHidden: model.showsHidden)
        progress = Timeline.progress(withDone.filter { $0.item.isIn(area: model.area) }, today: model.today)
        toRaise = MeetingCounts(items, today: model.today)
    }

    /// Every item row Agenda can show.
    var shown: [RowSource] {
        (parts.flatMap(\.1) + ahead.values.flatMap(\.self)).sources
    }

}

/// How many things there are to raise at each event's meeting, from the notes linked to the events'
/// series.
struct MeetingCounts {
    private var meetings: [Item] = []
    private var counts: [UUID: Int] = [:]

    init() {}

    init(_ items: [Item], today: LocalDate) {
        meetings = items.filter { $0.calendarEventID != nil && $0.bucket == .reference && $0.status == .open && !$0.isTrashed }
        counts = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, AgendaEvents.thingsToRaise(at: $0, today: today)) })
    }

    subscript(event: CalendarEvent) -> Int {
        AgendaEvents.linkedNote(for: event, in: meetings).flatMap { counts[$0.id] } ?? 0
    }
}

/// The time Agenda's page is drawn for, which moves on as each event ends.
@MainActor
@Observable
final class AgendaClock {
    var now = Date.now
}
