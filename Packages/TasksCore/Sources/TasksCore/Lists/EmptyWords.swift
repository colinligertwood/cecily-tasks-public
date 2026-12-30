import Foundation

/// What an empty screen says: a short headline and a line under it.
public struct EmptyWords: Equatable, Sendable {
    public let title: String
    public let line: String

    public init(_ title: String, _ line: String) {
        self.title = title
        self.line = line
    }

    /// Beside the events of a day or a longer stop, when there's nothing to do then.
    public static let nothingToDo = EmptyWords("Nothing to do", "Just show up.")
    /// Agenda's list for days that have passed.
    public static let alreadyHappened = EmptyWords("Already happened", "The Journal has the details.")
    /// The Journal for days that haven't come yet.
    public static let notYet = EmptyWords("Nothing yet", "Give it time.")

    /// Words on `today` for time ahead with nothing in it: "Nothing \(within)", or `start` with
    /// what it is, "\(start)'s open".
    static func open(within: String, start: String, on today: LocalDate) -> EmptyWords {
        let sets: [EmptyWords] = [
            .init("Nothing \(within)", "Yet."), .init("\(start)'s open", "All yours."),
            .init("\(start), wide open", "Lovely."), .init("Nothing \(within)", "Room to breathe."),
            .init("\(start)'s clear", "Lots of room."),
            .init("Nothing \(within)", "Cozy, then."), .init("\(start)'s open", "Quiet, like snow."),
            .init("Nothing \(within)", "Fresh as spring."), .init("\(start)'s clear", "Room to grow."),
            .init("Nothing \(within)", "Sunny outlook."), .init("\(start)'s open", "Long days ahead."),
            .init("Nothing \(within)", "Crisp and clear."), .init("\(start)'s clear", "Nicely settled."),
        ]
        return sets[EmptyDay.index(of: today)]
    }
}

/// Which of a screen's thirteen sets of words a day uses: one for each weekday, Monday to Friday,
/// then a Saturday and a Sunday for each season, winter (December to February), spring, summer
/// and fall.
public enum EmptyDay {
    public static func index(of day: LocalDate) -> Int {
        let weekday = day.weekday
        guard weekday == 1 || weekday == 7 else { return weekday - 2 }
        let season =
            switch day.month {
            case 12, 1, 2: 0
            case 3, 4, 5: 1
            case 6, 7, 8: 2
            default: 3
            }
        return 5 + season * 2 + (weekday == 7 ? 0 : 1)
    }
}

/// The screens that say something when there's nothing to show, each with its words for the day.
public enum EmptyScreen: String, CaseIterable, Sendable {
    case overview, today, later, inbox, inboxArea, waiting, actions, filtered, someday, reference, meetings, trash
    case search, searchNothing, reviewUnchanged, reviewAhead, inspector, notFound

    /// The screen's words on `day`.
    public func words(on day: LocalDate) -> EmptyWords {
        sets[EmptyDay.index(of: day)]
    }

    /// Thirteen sets, in `EmptyDay`'s order.
    var sets: [EmptyWords] {
        switch self {
        case .overview:
            [
                .init("Clean slate", "Fresh week, fresh board."), .init("Board's clear", "Nothing to move."),
                .init("Nothing in play", "Halfway and calm."), .init("All clear", "Not a tile in sight."),
                .init("Board's empty", "Early weekend, then."),
                .init("Clear board", "Blanket weather."), .init("Day off", "Hot drink, maybe."),
                .init("Clear board", "Windows open."), .init("Day off", "Birds are singing."),
                .init("Clear board", "Long light."), .init("Day off", "Shade's nice."),
                .init("Clear board", "Cozy season."), .init("Day off", "Slow and golden."),
            ]
        case .today:
            [
                .init("Nothing booked", "Suspiciously calm."), .init("Open day", "All yours, apparently."),
                .init("Wide open", "We won't tell."), .init("Nothing booked", "Nearly got away with it."),
                .init("Free day", "Well timed."),
                .init("Nothing booked", "Good day to stay in."), .init("Day of rest", "Warm and quiet."),
                .init("Nothing booked", "Light's back, at last."), .init("Day of rest", "Things are growing."),
                .init("Nothing booked", "Long day, too."), .init("Day of rest", "Nice out, probably."),
                .init("Nothing booked", "Leaves can wait."), .init("Day of rest", "Sweater weather."),
            ]
        case .later:
            [
                .init("Nothing later", "Fine by us."), .init("Future's open", "Bright, too."),
                .init("Nothing ahead", "Plenty of room."), .init("Later's clear", "No rush."),
                .init("All open later", "Good news, really."),
                .init("Nothing later", "Snug for now."), .init("Future's open", "Quiet as snow."),
                .init("Nothing later", "Room to bloom."), .init("Future's open", "Fresh, too."),
                .init("Nothing later", "Long days ahead."), .init("Future's open", "Sunny, maybe."),
                .init("Nothing later", "Leaves first."), .init("Future's open", "Crisp."),
            ]
        case .inbox:
            [
                .init("Clean start", "Won't last."), .init("Inbox empty", "Steady as she goes."),
                .init("All clear", "Not bad at all."), .init("Nothing left", "Show-off."),
                .init("Inbox empty", "Well earned."),
                .init("Nothing to decide", "Cozy."), .init("All quiet", "Snug."),
                .init("Nothing to decide", "Fresh."), .init("All quiet", "Spring cleaned."),
                .init("Nothing to decide", "Very summer of you."), .init("All quiet", "Lazy, the good kind."),
                .init("Nothing to decide", "Crisp."), .init("All quiet", "Settled in."),
            ]
        case .inboxArea:
            [
                "This area's clear", "Nothing in this area", "All clear here", "Quiet in this area", "This area's done",
                "Snug in here", "All quiet here", "Fresh in here", "All clear here", "Breezy in here", "Quiet in this area",
                "Crisp in here", "Settled in here",
            ].map { EmptyWords($0, "Other areas have more.") }
        case .waiting:
            [
                .init("Waiting on no one", "Fresh start."), .init("Nobody owes you", "Steady."),
                .init("No one's late", "Remarkable."), .init("Nothing outstanding", "Someone's organized."),
                .init("All squared away", "Well timed."),
                .init("Waiting on no one", "Nor should you."), .init("Nobody owes you", "Warm thought."),
                .init("Waiting on no one", "Breezy."), .init("Nobody owes you", "Fresh."),
                .init("Waiting on no one", "Easy days."), .init("Nobody owes you", "Sunny, that."),
                .init("Waiting on no one", "Crisp."), .init("Nobody owes you", "Cozy."),
            ]
        case .actions:
            [
                .init("No tasks", "Bold start."), .init("Plate's clear", "Unusual."),
                .init("Nothing to do", "Rare as hen's teeth."), .init("All done", "Someone's keen."),
                .init("Plate's clear", "Good timing."),
                .init("Nothing to do", "Hibernation approved."), .init("No tasks", "Restful."),
                .init("Nothing to do", "Fair enough."), .init("No tasks", "Spring in your step."),
                .init("Nothing to do", "As summer intended."), .init("No tasks", "Lazy days."),
                .init("Nothing to do", "The leaves can wait."), .init("No tasks", "Cozy."),
            ]
        case .filtered:
            [
                "Too narrow", "Nothing fits", "No match", "Very specific", "Picky, picky",
                "Nothing fits", "Too narrow", "No match", "Very specific", "Nothing fits", "Too narrow", "No match", "Picky, picky",
            ].map { EmptyWords($0, "Filters hide the rest.") }
        case .someday:
            [
                .init("Someday's empty", "Ambitious."), .init("No dreams on hold", "Yet."),
                .init("Nothing on hold", "Plenty of room."), .init("No big plans", "Still time."),
                .init("Someday's empty", "The weekend's young."),
                .init("Nothing on hold", "Daydreams count."), .init("No big plans", "Snug, though."),
                .init("Nothing on hold", "Room to grow."), .init("No big plans", "Seeds, maybe."),
                .init("Nothing on hold", "Hammock time."), .init("No big plans", "Fair enough."),
                .init("Nothing on hold", "Leaves first."), .init("No big plans", "Cozy, though."),
            ]
        case .reference:
            [
                .init("Empty cabinet", "Room for plenty."), .init("Nothing on file", "Yet."),
                .init("Clean files", "Tidy."), .init("No notes yet", "Lots of room."),
                .init("Cabinet's bare", "Nicely kept."),
                .init("Nothing on file", "Snug."), .init("Empty cabinet", "Quiet as snow."),
                .init("Nothing on file", "Spring cleaned."), .init("Empty cabinet", "Fresh."),
                .init("Nothing on file", "Light and breezy."), .init("Empty cabinet", "Easy days."),
                .init("Nothing on file", "Crisp."), .init("Empty cabinet", "Settled in."),
            ]
        case .meetings:
            [
                "No meetings", "No meetings yet", "No regulars", "Nothing recurring", "No standing meetings",
                "No meetings", "None yet", "No regulars", "Nothing recurring", "No meetings", "None yet",
                "No regulars", "Nothing recurring",
            ].map { EmptyWords($0, "Make one from an event on Agenda.") }
        case .trash:
            [
                .init("Trash empty", "Clean slate."), .init("Nothing tossed", "Tidy, as ever."),
                .init("Trash empty", "Nothing to regret."), .init("Spotless", "Showing off now."),
                .init("Trash empty", "Out with the old."),
                .init("Nothing to toss", "Feet up."), .init("Clean", "Snug."),
                .init("Nothing to toss", "Spring cleaned, then."), .init("Clean", "Fresh."),
                .init("Nothing to toss", "Light and breezy."), .init("Clean", "Breezy."),
                .init("Nothing to toss", "Just leaves."), .init("Clean", "All raked."),
            ]
        case .search:
            [
                "Search", "Find it", "Lost something?", "Look it up", "Search away",
                "Find it", "Search", "Lost something?", "Look it up", "Search away", "Find it", "Search", "Lost something?",
            ].map { EmptyWords($0, "Titles, notes, attachments, and events.") }
        case .searchNothing:
            [
                .init("Nothing found", "Other words, maybe."), .init("No luck", "Fewer words, perhaps."),
                .init("Came up empty", "Other words, maybe."), .init("Nothing matches", "Fewer words, perhaps."),
                .init("Not here", "Somewhere, though."),
                .init("Nothing found", "Snowed under, maybe."), .init("No luck", "It'll turn up."),
                .init("Nothing found", "Other words, maybe."), .init("No luck", "It'll turn up."),
                .init("Not here", "Somewhere, though."), .init("No luck", "It'll turn up."),
                .init("Nothing found", "Under the leaves, maybe."), .init("No luck", "It'll turn up."),
            ]
        case .reviewUnchanged:
            [
                .init("Nothing put off", "Strong start."), .init("All caught up", "Steady."),
                .init("No loose ends", "Nice."), .init("Right on top of it", "Well done."),
                .init("Ahead of the game", "As usual."),
                .init("All caught up", "Even now."), .init("Nothing put off", "Good on you."),
                .init("No loose ends", "Spring cleaned."), .init("Nothing put off", "Good on you."),
                .init("All caught up", "Even in summer."), .init("Nothing put off", "Good on you."),
                .init("No loose ends", "Nicely raked."), .init("Nothing put off", "Good on you."),
            ]
        case .reviewAhead:
            [
                .init("Four clear weeks", "Lovely."), .init("Nothing ahead", "Lucky you."),
                .init("Wide open", "Plenty of room."), .init("Clear month", "Nice."),
                .init("All open", "Good timing."),
                .init("Nothing ahead", "Restful."), .init("Four quiet weeks", "Snug."),
                .init("Nothing ahead", "Room to grow."), .init("Four clear weeks", "Fresh."),
                .init("Nothing ahead", "Long days, too."), .init("Four open weeks", "Sunny, maybe."),
                .init("Nothing ahead", "Leaves first."), .init("Four clear weeks", "Crisp."),
            ]
        case .inspector:
            [
                "No selection", "Nothing selected", "Nothing here", "Nothing chosen", "No selection",
                "Nothing selected", "Nothing here", "Nothing chosen", "No selection", "Nothing selected", "Nothing here",
                "Nothing chosen", "No selection",
            ].map { EmptyWords($0, "Details show up here.") }
        case .notFound:
            [
                "Not found", "Gone", "Vanished", "Missing", "Not here",
                "Gone", "Not found", "Vanished", "Missing", "Not here", "Gone", "Not found", "Vanished",
            ].map { EmptyWords($0, "Moved or deleted.") }
        }
    }
}

extension TimelineStop {
    /// What the stop says when nothing's there, on `today`: Today's and Later's words, or for any
    /// other stop words with its name, "Nothing Wednesday" or "November's open".
    public func empty(today: LocalDate) -> EmptyWords {
        switch kind {
        case .today: return EmptyScreen.today.words(on: today)
        case .later: return EmptyScreen.later.words(on: today)
        default: break
        }
        let name = heading(today: today)
        let start =
            switch kind {
            case .day where today.days(to: first) == 1: "Tomorrow"
            case .thisWeek: "This week"
            case .nextWeek: "Next week"
            default: name
            }
        let within =
            switch kind {
            case .month: "in " + name
            case .day where today.days(to: first) == 1: "tomorrow"
            case .thisWeek: "this week"
            case .nextWeek: "next week"
            default: name
            }
        return .open(within: within, start: start, on: today)
    }
}
