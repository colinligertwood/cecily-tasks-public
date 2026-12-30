import Foundation

/// One day's calendar events laid out to scale: the hours the day shows, and where each event is
/// in them, in hours from midnight. One that starts during another lies over it, a little further
/// in, so the other's start and its name still show. Those that start too close together for that
/// share the width, each lying over the end of the one before.
public struct DayLayout: Equatable, Sendable {
    /// A timed event on the day.
    public struct Block: Equatable, Sendable {
        public let event: CalendarEvent
        /// Where it's drawn from and to, at least the layout's `least` long.
        public let start: Double
        public let end: Double
        /// Where its left edge is, as a share of the width, from 0. Its right edge is at the end.
        public let left: Double
    }

    /// The hours a day shows, unless its events stretch them.
    public static let usualHours = 8...18
    /// The furthest in an event starts for lying over others.
    private static let mostLeft = 0.75

    /// The first and last of the day's hours.
    public let hours: ClosedRange<Int>
    /// The timed events, by when they start, each over any before it that it overlaps.
    public let blocks: [Block]
    /// The events that last the whole day, in their order.
    public let allDay: [CalendarEvent]
    /// Where `now` is in the hours; nil when it's before or after them, or the day isn't today.
    public let now: Double?

    /// Lays out `events`, those on `day`, in `hours`. An event shorter than `least` hours, the
    /// height of its name, is drawn that long, and one that goes past the hours is cut off there;
    /// one that's over before them is left out. One shorter than `roomy` hours is drawn up to that
    /// long, as far as the next one's start. One that lies over another starts `indent`, a share of
    /// the width, further in.
    public init(
        _ events: [CalendarEvent], on day: LocalDate, hours: ClosedRange<Int>, now: Date? = nil, least: Double, roomy: Double = 0, indent: Double,
        in calendar: Calendar
    ) {
        self.hours = hours
        allDay = events.filter { $0.fills(day, in: calendar) }
        let (first, last) = (Double(hours.lowerBound), Double(hours.upperBound))
        self.now = now.map { Self.hour(of: $0, on: day, in: calendar) }.flatMap { (first...last).contains($0) ? $0 : nil }
        let drawn = events.filter { !$0.fills(day, in: calendar) }.compactMap { event -> Span? in
            let start = Self.hour(of: event.start, on: day, in: calendar)
            let end = min(Self.hour(of: event.end, on: day, in: calendar), last)
            guard start >= first || end > first, start < last else { return nil }
            let from = max(min(start, last - least), first)
            return Span(event: event, start: from, end: max(end, from + least))
        }
        .sorted { ($0.start, -$0.end, $0.event.title) < ($1.start, -$1.end, $1.event.title) }
        let lengthened = Self.lengthened(drawn, to: roomy, least: least, last: last)
        blocks = Self.placed(Self.together(lengthened, within: least), indent: indent)
    }

    /// The hours that show every one of `events` on `day`: the usual ones, from the hour an earlier
    /// one starts, to the hour a later one ends. One that goes on into the next day stretches them
    /// only to the hour it starts in, and one from the day before from the hour it ends in, or to
    /// it when that's later than the rest.
    public static func hours(of events: [CalendarEvent], on day: LocalDate, in calendar: Calendar) -> ClosedRange<Int> {
        var (first, last) = (Double(usualHours.lowerBound), Double(usualHours.upperBound))
        for event in events where !event.fills(day, in: calendar) {
            if event.firstDay == day {
                let start = hour(of: event.start, on: day, in: calendar)
                first = min(first, start)
                last = max(last, start.rounded(.down) + 1)
            }
            if event.lastDay == day {
                let end = hour(of: event.end, on: day, in: calendar)
                if event.firstDay < day { first = min(first, max(end.rounded(.up) - 1, 0)) }
                last = max(last, end)
            }
        }
        return Int(first.rounded(.down))...min(Int(last.rounded(.up)), 24)
    }

    private struct Span {
        let event: CalendarEvent
        let start: Double
        var end: Double
    }

    /// The clock's hour at `date`, 9.5 at half past nine; 0 before `day` and 24 after it.
    private static func hour(of date: Date, on day: LocalDate, in calendar: Calendar) -> Double {
        let on = LocalDate(date, in: calendar)
        if on != day { return on < day ? 0 : 24 }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return Double(time.hour ?? 0) + Double(time.minute ?? 0) / 60
    }

    /// `spans`, by when they start, with those shorter than `roomy` as long as that, or as far as
    /// the next that starts at least `least` after, or `last`, when that's sooner.
    private static func lengthened(_ spans: [Span], to roomy: Double, least: Double, last: Double) -> [Span] {
        spans.enumerated().map { index, span in
            let next = spans[(index + 1)...].first { $0.start >= span.start + least - tolerance }?.start ?? last
            var span = span
            span.end = max(span.end, min(span.start + roomy, next))
            return span
        }
    }

    /// `spans`, by when they start, in runs of those that start less than `least` after the run's
    /// first, whose name they would cover.
    private static func together(_ spans: [Span], within least: Double) -> [[Span]] {
        var runs: [[Span]] = []
        for span in spans {
            if let first = runs.last?.first, span.start < first.start + least - tolerance {
                runs[runs.count - 1].append(span)
            } else {
                runs.append([span])
            }
        }
        return runs
    }

    /// Less than a minute, so events back to back don't overlap by rounding.
    private static let tolerance = 0.001

    /// The runs' blocks. A run starts further in than any earlier block that's still going, and
    /// shares the width from there.
    private static func placed(_ runs: [[Span]], indent: Double) -> [Block] {
        var blocks: [Block] = []
        for run in runs {
            let start = run[0].start
            let under = blocks.filter { $0.end > start + tolerance }.map(\.left).max()
            let left = under.map { min($0 + indent, mostLeft) } ?? 0
            for (index, span) in run.enumerated() {
                blocks.append(
                    Block(event: span.event, start: span.start, end: span.end, left: left + (1 - left) * Double(index) / Double(run.count)))
            }
        }
        return blocks
    }
}
