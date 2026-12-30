import Foundation

/// What a logged journal line says, a sentence for each change: "Due Friday, November 13, was
/// Monday, November 16.", "Moved to Waiting, from Actions.", "Done."
public struct JournalWords: Equatable {
    /// The year days are said without; a day in another year says its year.
    public let year: Int
    public let calendar: Calendar
    public let locale: Locale

    public init(year: Int, calendar: Calendar, locale: Locale = .current) {
        self.year = year
        self.calendar = calendar
        self.locale = locale
    }

    /// A sentence for each of `changes`, in their order, from `values`, leaving out a change to an
    /// item's place in its list, and its subtasks, which their own lines say, and its list when
    /// it's made, which says where it was added.
    public func sentences(_ changes: [ItemDay.Change], _ values: [ItemDay.Change: JournalChange]) -> [String] {
        changes.compactMap { change in
            switch change {
            case .order, .subtasks: return nil
            case .list where changes.contains(.made): return nil
            default: return sentence(change, values[change])
            }
        }
    }

    /// The sentence for `change`, set as `value` has it, or what changed when nothing was kept.
    public func sentence(_ change: ItemDay.Change, _ value: JournalChange?) -> String {
        switch change {
        case .done: return "Done."
        case .reopened: return "Opened again."
        case .dropped: return "Dropped."
        case .trashed: return "Moved to the Trash."
        case .putBack: return "Put back."
        case .deleted: return "Deleted for good."
        case .notes: return "Notes edited."
        case .order, .subtasks: return "\(Self.names[change] ?? "") changed."
        default: break
        }
        guard let value else {
            switch change {
            case .made: return "Added."
            case .raised: return "Raised at a meeting."
            default: return "\(Self.names[change] ?? "Details") changed."
            }
        }
        let now = value.now
        let was = value.was.flatMap { $0.isCleared || $0 == now ? nil : $0 }
        func with(_ text: String, was word: (JournalValue) -> String?) -> String {
            guard let was, let said = word(was) else { return text + "." }
            return "\(text), was \(said)."
        }
        switch change {
        case .made:
            return "Added to \(place(now.text))."
        case .list:
            guard let was, let from = was.text else { return "Moved to \(place(now.text))." }
            return "Moved to \(place(now.text)), from \(place(from))."
        case .title:
            guard let title = now.text else { return "Title changed." }
            guard let old = was?.text else { return "Renamed “\(title)”." }
            return "Renamed from “\(old)” to “\(title)”."
        case .area:
            guard let area = now.text else { return "Area taken off." }
            return with("Area: \(area)", was: \.text)
        case .task:
            guard let task = now.text else { return was?.text.map { "Taken out of “\($0)”." } ?? "Taken out of its task." }
            return with("Moved under “\(task)”", was: { $0.text.map { "under “\($0)”" } })
        case .contexts:
            guard let contexts = now.texts, !contexts.isEmpty else { return "Contexts taken off." }
            return with("Contexts: \(listed(contexts))", was: { $0.texts.map(listed) })
        case .scheduled:
            guard let day = now.day else { return "No longer scheduled." }
            return with("Scheduled for \(when(day, at: now.time))", was: { old in old.day.map { when($0, at: old.time) } })
        case .due:
            guard let day = now.day else { return "No longer due." }
            return with("Due \(said(day))", was: { $0.day.map(said) })
        case .hideUntil:
            guard let day = now.day else { return "No longer hidden." }
            return with("Hidden until \(said(day))", was: { $0.day.map(said) })
        case .followUp:
            guard let day = now.day else { return "Follow-up taken off." }
            return with("Follow up on \(said(day))", was: { $0.day.map(said) })
        case .waitingFor:
            guard let person = now.text else { return "No longer waiting." }
            return with("Waiting for \(person)", was: \.text)
        case .promisedTo:
            guard let people = now.texts, !people.isEmpty else { return "No longer promised to anyone." }
            return with("Promised to \(listed(people))", was: { $0.texts.map(listed) })
        case .time:
            guard let time = now.text.flatMap(TimeEstimate.init) else { return "Time taken off." }
            return with("Time: \(time.name)", was: { $0.text.flatMap(TimeEstimate.init)?.name })
        case .energy:
            guard let energy = now.text.flatMap(Energy.init) else { return "Energy taken off." }
            return with("Energy: \(energy.name)", was: { $0.text.flatMap(Energy.init)?.name })
        case .repeats:
            guard let rule = now.rule else { return "No longer repeats." }
            return with("Repeats: \(rule.summary)", was: { $0.rule?.summary })
        case .oneAtATime:
            return now.flag == true ? "One at a time." : "No longer one at a time."
        case .raiseAt:
            guard let meetings = now.texts, !meetings.isEmpty else { return "No longer to raise at a meeting." }
            return "To raise at \(listed(meetings))."
        case .event:
            return now.flag == true ? "Linked to an event." : "No longer linked to an event."
        case .fromMeeting:
            guard let meeting = now.text else { return "No longer from a meeting." }
            return with("From “\(meeting)”", was: { $0.text.map { "from “\($0)”" } })
        case .attachments:
            guard let files = now.texts, !files.isEmpty else { return "Attachments taken off." }
            return "Attachments: \(listed(files))."
        case .raised:
            let meetings = listed(now.texts ?? [])
            guard !meetings.isEmpty else { return "Raised at a meeting." }
            return now.flag == false ? "No longer raised at \(meetings)." : "Raised at \(meetings)."
        case .notes, .order, .subtasks, .done, .reopened, .dropped, .trashed, .putBack, .deleted:
            return ""
        }
    }

    /// The changes only named, in one line: "Also changed its contexts and time.", or alone,
    /// with nothing said before it, "Changed its contexts and time."; nil for none.
    public func also(_ changes: [ItemDay.Change], alone: Bool = false) -> String? {
        let named = changes.compactMap { Self.nouns[$0] }
        guard !named.isEmpty else { return alone ? "Changed." : nil }
        return "\(alone ? "Changed" : "Also changed") its \(listed(named))."
    }

    /// A task's subtasks changed one way, in one line: "Added: Book the plumber and Order tiles."
    public func subtasks(_ titles: [String], _ change: ItemDay.Change) -> String {
        let verb: String
        switch change {
        case .made: verb = "Added"
        case .done: verb = "Done"
        case .reopened: verb = "Opened again"
        case .dropped: verb = "Dropped"
        case .trashed: verb = "Moved to the Trash"
        case .putBack: verb = "Put back"
        case .deleted: verb = "Deleted"
        default: verb = "Moved"
        }
        return "\(verb): \(listed(titles.map { $0.isEmpty ? "Untitled" : $0 }))."
    }

    /// The lines taken out of the notes, after those added: "and 1 line taken out".
    public func linesTakenOut(_ count: Int) -> String {
        count == 1 ? "and 1 line taken out" : "and \(count) lines taken out"
    }

    /// Lines added to the notes as Markdown to draw, in their order, without the indent they all
    /// start with, so lines from inside a list or under another line read as they do in the
    /// notes rather than as code.
    public static func quoted(_ lines: [String]) -> String {
        let indents = lines.filter { !$0.allSatisfy(\.isWhitespace) }.map { $0.prefix { $0 == " " || $0 == "\t" } }
        guard var shared = indents.first else { return lines.joined(separator: "\n") }
        for indent in indents.dropFirst() {
            shared = shared.prefix(zip(shared, indent).prefix { $0 == $1 }.count)
        }
        return lines.map { $0.hasPrefix(shared) ? String($0.dropFirst(shared.count)) : $0 }.joined(separator: "\n")
    }

    /// The lines added to the notes not shown: "and 11 more lines".
    public func moreLines(_ count: Int) -> String {
        count == 1 ? "and 1 more line" : "and \(count) more lines"
    }

    /// Each detail as it's named among others changed.
    static let nouns: [ItemDay.Change: String] = [
        .title: "title", .notes: "notes", .area: "area", .task: "task", .subtasks: "subtasks", .contexts: "contexts",
        .hideUntil: "Hide Until day", .followUp: "follow-up day", .promisedTo: "who it's for", .time: "time", .energy: "energy",
        .repeats: "repeat", .oneAtATime: "One at a Time", .raiseAt: "meetings to raise it at", .event: "event", .fromMeeting: "meeting",
        .attachments: "attachments",
    ]

    /// A day: "Friday, November 13", with its year when it's another year's.
    public func said(_ day: LocalDate) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).month(.wide).day()
        if day.year != year { style = style.year() }
        return day.date(in: calendar).formatted(style)
    }

    /// A time of day: "9:30 AM".
    public func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute())
    }

    /// A day, at a time of day when there is one: "Friday, November 13 at 9:30 AM".
    func when(_ day: LocalDate, at time: Date?) -> String {
        guard let time else { return said(day) }
        let clock = time.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute())
        return "\(said(day)) at \(clock)"
    }

    /// Names, with the Oxford comma: "Calls", "Calls and Errands", "Calls, Errands, and Home".
    func listed(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: "\(names[0]) and \(names[1])"
        default: names.dropLast().joined(separator: ", ") + ", and " + (names.last ?? "")
        }
    }

    /// A list by name, as it's said after "to": "the Inbox", "Actions", "the Trash".
    func place(_ raw: String?) -> String {
        guard let list = raw.flatMap(Bucket.init) else { return "another list" }
        switch list {
        case .inbox, .trash: return "the \(list.title)"
        default: return list.title
        }
    }

    /// Each detail's name, for a change whose value wasn't kept.
    static let names: [ItemDay.Change: String] = [
        .title: "Title", .list: "List", .area: "Area", .task: "Task", .subtasks: "Subtasks", .contexts: "Contexts",
        .scheduled: "Scheduled day", .due: "Due date", .hideUntil: "Hide Until", .followUp: "Follow-up", .waitingFor: "Waiting For",
        .promisedTo: "Promised To", .time: "Time", .energy: "Energy", .repeats: "Repeat", .oneAtATime: "One at a Time",
        .raiseAt: "Raise At", .event: "Event", .fromMeeting: "From", .attachments: "Attachments", .order: "Order",
    ]
}
