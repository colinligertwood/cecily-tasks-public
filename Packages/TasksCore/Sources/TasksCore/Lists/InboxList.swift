import Foundation

/// The Inbox's groups and words: the rows by when they came in, and when it
/// was last emptied.
public enum InboxList {
    /// The Inbox's items: those in it, open or done, but not dropped or in the Trash.
    public static let items = #Predicate<Item> { $0.bucketRaw == "inbox" && $0.statusRaw != "dropped" && $0.trashedAt == nil }

    /// The Inbox's open items, which its count counts.
    public static let open = #Predicate<Item> { $0.bucketRaw == "inbox" && $0.statusRaw == "open" && $0.trashedAt == nil }

    /// When an item came in, as the Inbox groups it, as Finder groups files by date: Today,
    /// Yesterday, Previous 7 Days, Previous 30 Days, then each of the twelve months before this one
    /// by its name ("October", "December 2025" in another year), then each year before those
    /// ("2024"). Periods sort newest first.
    public struct Period: Hashable, Comparable, Sendable, Identifiable {
        /// Its place among the periods, newest first.
        let rank: Int
        public let name: String

        public var id: String { name }

        public static let today = Period(rank: 0, name: "Today")
        public static let yesterday = Period(rank: 1, name: "Yesterday")
        /// Two to seven days ago.
        public static let previousWeek = Period(rank: 2, name: "Previous 7 Days")
        /// Eight to thirty days ago.
        public static let previousMonth = Period(rank: 3, name: "Previous 30 Days")

        public static func < (a: Period, b: Period) -> Bool { a.rank < b.rank }
    }

    /// When `item` came in, by the day it was captured, with days starting at `boundary`.
    public static func period(of item: Item, today: LocalDate, boundary: DayBoundary, in calendar: Calendar) -> Period {
        period(of: boundary.day(at: item.createdAt, in: calendar), today: today, in: calendar)
    }

    /// The period `day` is in, seen from `today`, a month named in `calendar`'s time zone.
    public static func period(of day: LocalDate, today: LocalDate, in calendar: Calendar) -> Period {
        let daysAgo = day.days(to: today)
        if daysAgo <= 0 { return .today }
        if daysAgo == 1 { return .yesterday }
        if daysAgo <= 7 { return .previousWeek }
        if daysAgo <= 30 { return .previousMonth }
        let monthsAgo = (today.year - day.year) * 12 + today.month - day.month
        guard monthsAgo <= 12 else { return Period(rank: 100 + today.year - day.year, name: "\(day.year)") }
        let date = day.date(in: calendar, hour: 12)
        let name = day.year == today.year ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.month(.wide).year())
        return Period(rank: 3 + monthsAgo, name: name)
    }

    /// `rows`, a list's rows in their order, by when the row at the top of each came in, the
    /// newest period first; a nested row goes with the row it's under.
    public static func byPeriod(_ rows: [ListRow], today: LocalDate, boundary: DayBoundary, in calendar: Calendar) -> [(
        period: Period, rows: [ListRow]
    )] {
        var grouped: [Period: [ListRow]] = [:]
        var period: Period?
        for row in rows {
            if !row.isSubItem || period == nil { period = self.period(of: row.item, today: today, boundary: boundary, in: calendar) }
            if let period { grouped[period, default: []].append(row) }
        }
        return grouped.keys.sorted().compactMap { period in grouped[period].map { (period, $0) } }
    }

    /// What the empty Inbox says under its title: when it was last emptied, at `emptiedAt`, or
    /// else, when it never has been, what it's for on `today`.
    public static func emptiedLine(at emptiedAt: Date?, today: LocalDate, now: Date, boundary: DayBoundary, in calendar: Calendar) -> String {
        guard let emptiedAt else { return EmptyScreen.inbox.words(on: today).line }
        return emptied(at: emptiedAt, now: now, boundary: boundary, in: calendar) + "."
    }

    /// "Cleared this morning", "Cleared yesterday", "Cleared on Monday", "Cleared on 12 October".
    public static func emptied(at moment: Date, now: Date, boundary: DayBoundary, in calendar: Calendar) -> String {
        let today = boundary.day(at: now, in: calendar)
        let day = boundary.day(at: moment, in: calendar)
        guard day >= today else {
            return "Cleared " + (day == today.adding(days: -1) ? "yesterday" : "on " + dayName(day, today: today, in: calendar))
        }
        let hour = calendar.component(.hour, from: moment)
        return hour < 12 ? "Cleared this morning" : hour < 17 ? "Cleared this afternoon" : "Cleared this evening"
    }

    /// "today", "yesterday", a weekday in the last week, or a day and month.
    private static func dayName(_ day: LocalDate, today: LocalDate, in calendar: Calendar) -> String {
        if day >= today { return "today" }
        if day == today.adding(days: -1) { return "yesterday" }
        if day > today.adding(days: -7) { return Recurrence.english.weekdaySymbols[day.weekday - 1] }
        return "\(day.day) \(Recurrence.english.monthSymbols[day.month - 1])"
    }
}
