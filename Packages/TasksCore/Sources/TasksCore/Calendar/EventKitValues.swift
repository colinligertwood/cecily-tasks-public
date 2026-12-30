import EventKit
import Foundation

extension Recurrence {
    /// An EventKit repeat rule as a recurrence, for its summary.
    public init(_ rule: EKRecurrenceRule) {
        let frequency: Recurrence.Frequency =
            switch rule.frequency {
            case .daily: .daily
            case .weekly: .weekly
            case .monthly: .monthly
            case .yearly: .yearly
            @unknown default: .daily
            }
        let days = (rule.daysOfTheWeek ?? []).compactMap { day in
            Recurrence.Weekday(rawValue: day.dayOfTheWeek.rawValue).map { Recurrence.WeekdayNumber($0, day.weekNumber == 0 ? nil : day.weekNumber) }
        }
        let end: Recurrence.End =
            if let date = rule.recurrenceEnd?.endDate {
                .until(LocalDate(date, in: .current))
            } else if let count = rule.recurrenceEnd?.occurrenceCount, count > 0 {
                .count(count)
            } else {
                .never
            }
        self.init(
            frequency, interval: max(rule.interval, 1), byDay: days, byMonthDay: (rule.daysOfTheMonth ?? []).map(\.intValue),
            byMonth: (rule.monthsOfTheYear ?? []).map(\.intValue), bySetPosition: (rule.setPositions ?? []).map(\.intValue),
            weekStart: Recurrence.Weekday(rawValue: rule.firstDayOfTheWeek) ?? .monday, end: end)
    }
}

extension EventPerson {
    /// Someone invited to an event as EventKit has them, named `name` when that's known (from
    /// Contacts), or else as the event names them.
    public init(_ participant: EKParticipant, name: String?) {
        let reply: EventPerson.Reply =
            switch participant.participantStatus {
            case .accepted, .completed, .inProcess: .accepted
            case .tentative: .maybe
            case .declined: .declined
            default: .noResponse
            }
        let email = participant.url.scheme?.lowercased() == "mailto" ? (participant.url as NSURL).resourceSpecifier : nil
        self.init(
            name: name ?? participant.name, email: email, reply: reply, isYou: participant.isCurrentUser,
            isOptional: participant.participantRole == .optional,
            isRoom: participant.participantType == .room || participant.participantType == .resource)
    }
}

/// Links that show an event in the Calendar app.
public enum CalendarLink {
    /// `ical://ekevent/`, then for an occurrence of an event that repeats or was changed from its
    /// series its start (in UTC, or the day of an all-day event, where it is) and a slash, then
    /// the event's identifier on the device. Nil without an identifier.
    public static func show(identifier: String, start: Date, isAllDay: Bool, isOccurrence: Bool, in timeZone: TimeZone = .current) -> URL? {
        guard !identifier.isEmpty else { return nil }
        let occurrence = isOccurrence ? stamp(start, isAllDay: isAllDay, in: timeZone) + "/" : ""
        return URL(string: "ical://ekevent/\(occurrence)\(identifier)?method=show&options=more")
    }

    /// "20261105T150000Z", in UTC, or for an all-day event its day in `timeZone`, "20261105".
    static func stamp(_ date: Date, isAllDay: Bool, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = isAllDay ? timeZone : .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return isAllDay ? day : day + String(format: "T%02d%02d%02dZ", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
