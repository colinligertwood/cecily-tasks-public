import Foundation

/// A run of days with none left out: one day, a week, a month, or any others in a row.
public struct DayRun: Hashable, Sendable {
    public let first: LocalDate
    public let last: LocalDate

    /// One day.
    public init(_ day: LocalDate) {
        self.init(from: day, to: day)
    }

    /// The days from one of `a` and `b` to the other, whichever comes first.
    public init(from a: LocalDate, to b: LocalDate) {
        first = min(a, b)
        last = max(a, b)
    }

    /// The seven days of the week `day` is in. Weeks start on `weekStart` (1 is Sunday).
    public static func week(of day: LocalDate, weekStart: Int) -> DayRun {
        let start = day.adding(days: -((day.weekday - weekStart + 7) % 7))
        return DayRun(from: start, to: start.adding(days: 6))
    }

    /// The whole of the month `day` is in.
    public static func month(of day: LocalDate) -> DayRun {
        DayRun(
            from: LocalDate(day.year, day.month, 1),
            to: LocalDate(day.year, day.month, LocalDate.daysIn(month: day.month, year: day.year)))
    }

    public var isOneDay: Bool { first == last }

    /// How many days it is.
    public var count: Int { first.days(to: last) + 1 }

    public func contains(_ day: LocalDate) -> Bool { day >= first && day <= last }

    public func contains(_ other: DayRun) -> Bool { contains(other.first) && contains(other.last) }

    /// Those of `runs` that aren't all in `standing`, in order, leaving out any that another has all of.
    public static func needed(_ runs: [DayRun], besides standing: DayRun) -> [DayRun] {
        let longestFirst = runs.sorted { ($0.count, $1.first) > ($1.count, $0.first) }
        let needed = longestFirst.reduce(into: [DayRun]()) { needed, run in
            if !standing.contains(run), !needed.contains(where: { $0.contains(run) }) { needed.append(run) }
        }
        return needed.sorted { $0.first < $1.first }
    }

    /// The run as long as this one that starts the day after it ends, or with `steps` of -1 ends
    /// the day before it starts, and so on for further ones.
    public func stepped(by steps: Int) -> DayRun {
        DayRun(from: first.adding(days: steps * count), to: last.adding(days: steps * count))
    }

    /// Its days in words: "Wednesday, December 30" for one, "January 12 – 14" for several, with the
    /// year when it isn't `today`'s.
    public func name(today: LocalDate) -> String {
        let (start, end) = (first.date(in: .current, hour: 12), last.date(in: .current, hour: 12))
        let isThisYear = first.year == today.year && last.year == today.year
        if isOneDay {
            let style = Date.FormatStyle().weekday(.wide).day().month(.wide)
            return start.formatted(isThisYear ? style : style.year())
        }
        let style = Date.IntervalFormatStyle().day().month(.wide)
        return (start..<end).formatted(isThisYear ? style : style.year())
    }
}

extension DayRun {
    /// What a list of what there is to do on these days says when there's nothing, on `today`:
    /// Today's words for today, that they've passed for days that have, words with the name of a day
    /// in the next week, this week, next week or a month, and for any others, words without one.
    public func empty(today: LocalDate, weekStart: Int) -> EmptyWords {
        if last < today { return .alreadyHappened }
        func stop(_ kind: TimelineStop.Kind) -> EmptyWords {
            TimelineStop(kind: kind, first: first, last: last).empty(today: today)
        }
        if isOneDay, first == today { return stop(.today) }
        if isOneDay, today.days(to: first) < 7 { return stop(.day) }
        if self == .week(of: today, weekStart: weekStart) { return stop(.thisWeek) }
        if self == .week(of: today.adding(days: 7), weekStart: weekStart) { return stop(.nextWeek) }
        if self == .month(of: first) { return stop(.month) }
        return .open(within: "planned", start: isOneDay ? "The day" : "The way", on: today)
    }

    /// What the Journal says when there's nothing in it on these days, on `today`.
    public func emptyJournal(today: LocalDate) -> EmptyWords {
        if first > today { return .notYet }
        let title =
            isOneDay ? (first == today ? "Nothing yet today" : "Nothing on this day") : contains(today) ? "Nothing yet" : "Nothing on these days"
        return EmptyWords(title, "Entries you write, and the changes you make to items, are kept here by the day.")
    }
}
