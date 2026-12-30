import Foundation

/// A short fact about a row, shown as a tag: "Calls", "Fri, Nov 6".
public struct RowTag: Identifiable, Hashable, Sendable {
    public let text: String
    public let symbol: String
    public var isOverdue = false
    /// It's a due date of today, whose flag a row draws in the text's own colour.
    public var isDueToday = false
    /// Its day to start has passed, which a row shows in the caution colour.
    public var isLate = false
    /// Shown lighter than other tags, for a detail that only says why a row is there.
    public var isDimmed = false
    /// The text in words, for when the symbol isn't seen: "due Fri, Nov 6" for "Fri, Nov 6".
    public var spoken: String
    /// More than the tag says, shown when the pointer rests on it.
    public var help: String?

    public var id: String { symbol + text }

    public init(_ text: String, symbol: String, isOverdue: Bool = false, isDimmed: Bool = false, spoken: String? = nil, help: String? = nil) {
        self.text = text
        self.symbol = symbol
        self.isOverdue = isOverdue
        self.isDimmed = isDimmed
        self.spoken = spoken ?? text
        self.help = help
    }

    public init(area: Area) {
        self.init(area.displayName, symbol: ItemField.area.symbol)
    }

    /// How many things there are to raise at an event: "3", with the checklist symbol.
    public static func subtasks(_ count: Int) -> RowTag {
        RowTag("\(count)", symbol: "checklist", spoken: "\(count) to raise")
    }
}

/// What's known about an item, as tags for each field in the row's order, then its marks
/// (attachments). `eventTitle` is the title of the calendar event series it's linked to, when
/// that's known.
public struct ItemDetails {
    public let item: Item
    public let today: LocalDate
    public let eventTitle: String?
    /// The meeting whose To Raise list the row is in, which its Raise At leaves out.
    public let listMeeting: UUID?

    public init(item: Item, today: LocalDate, eventTitle: String? = nil, listMeeting: UUID? = nil) {
        self.item = item
        self.today = today
        self.eventTitle = eventTitle
        self.listMeeting = listMeeting
    }

    /// The field's tags: none when it's empty, otherwise one, with the field's symbol.
    public func tags(_ field: ItemField) -> [RowTag] {
        switch field {
        case .due:
            return item.day(.due).map { day in
                let text = CaptureDraft.format(day)
                let isOverdue = item.isOverdue(.due, today: today)
                return [RowTag(text, symbol: field.symbol(overdue: isOverdue), isOverdue: isOverdue, spoken: "due " + text)]
            } ?? []
        case .scheduled:
            return item.day(.scheduled).map { day in
                let text = CaptureDraft.format(day)
                let isOverdue = item.isOverdue(.scheduled, today: today)
                return [RowTag(text, symbol: field.symbol(overdue: isOverdue), isOverdue: isOverdue, spoken: "scheduled " + text)]
            } ?? []
        case .hideUntil:
            return item.day(.hideUntil).flatMap { day in
                guard day > today else { return nil }
                let text = CaptureDraft.format(day)
                return [RowTag(text, symbol: field.symbol, isDimmed: true, spoken: "hidden until " + text)]
            } ?? []
        case .repeats:
            return item.repeatRule.map { repetition in
                guard let rule = repetition.rule else { return [RowTag("Repeats", symbol: field.symbol, spoken: "repeats")] }
                return [RowTag(rule.label, symbol: field.symbol, spoken: "repeats " + rule.summary, help: rule.summary)]
            } ?? []
        case .meeting:
            return item.calendarEventID.map { _ in
                let text = eventTitle.map { $0.isEmpty ? "Untitled" : $0 } ?? "Calendar Event"
                return [RowTag(text, symbol: field.symbol, spoken: "event " + text)]
            } ?? []
        case .followUp:
            return item.day(.followUp).map { day in
                let text = CaptureDraft.format(day)
                return [RowTag(text, symbol: field.symbol, spoken: "follow up " + text)]
            } ?? []
        case .project:
            return item.project.map { [RowTag($0.displayTitle, symbol: field.symbol)] } ?? []
        case .fromMeeting:
            return item.fromMeeting.flatMap { meeting in
                meeting.id == listMeeting ? nil : [RowTag(meeting.displayTitle, symbol: field.symbol, spoken: "from " + meeting.displayTitle)]
            } ?? []
        case .raiseAt:
            return item.meetingsToRaiseAt.filter { $0.id != listMeeting }.map {
                RowTag($0.displayTitle, symbol: field.symbol, spoken: "raise at " + $0.displayTitle)
            }
        case .contexts:
            let names = (item.contexts ?? []).map(\.name).sorted()
            return names.isEmpty ? [] : [RowTag(names.joined(separator: ", "), symbol: field.symbol)]
        case .waitingFor:
            return item.waitingOn.map { [RowTag($0, symbol: field.symbol, spoken: "waiting for \($0)")] } ?? []
        case .promisedTo:
            let names = item.promisedTo.joined(separator: ", ")
            return names.isEmpty ? [] : [RowTag("for \(names)", symbol: field.symbol, spoken: "for \(names)")]
        case .area:
            return (item.area ?? item.project?.area).map { [RowTag(area: $0)] } ?? []
        case .timeEstimate:
            return item.timeEstimate.map { [RowTag($0.name, symbol: field.symbol, spoken: "takes " + $0.name)] } ?? []
        case .energy:
            return item.energy.map { [RowTag($0.name, symbol: field.symbol, spoken: $0.name + " energy", help: $0.name + " energy")] } ?? []
        }
    }

    /// The field's tags as a row shows them: a date that's passed says how long ago, and any other
    /// in a few words by how near it is (`near(_:today:calendar:)`), with the date itself as its
    /// help. A due date of today has the filled flag, as one that's passed does.
    public func rowTags(_ field: ItemField) -> [RowTag] {
        guard [.due, .scheduled, .followUp, .hideUntil].contains(field), let day = item.day(field) else { return tags(field) }
        guard field == .due || field == .scheduled, item.isOverdue(field, today: today) else {
            return tags(field).map { tag in
                let isDueToday = field == .due && day == today
                var shown = RowTag(
                    Self.near(day, today: today), symbol: isDueToday ? field.symbol(overdue: true) : tag.symbol, isOverdue: tag.isOverdue,
                    isDimmed: tag.isDimmed, spoken: tag.spoken, help: tag.spoken.prefix(1).uppercased() + tag.spoken.dropFirst())
                shown.isDueToday = isDueToday
                return shown
            }
        }
        let days = day.days(to: today)
        let date = CaptureDraft.format(day)
        let late = days == 1 ? "Yesterday" : "\(days) days ago"
        if field == .due {
            return [RowTag(late, symbol: field.symbol(overdue: true), isOverdue: true, spoken: "due \(date), overdue", help: "Due \(date)")]
        }
        var tag = RowTag(late, symbol: field.symbol(overdue: true), spoken: "scheduled \(date), \(late.lowercased())", help: "Scheduled \(date)")
        tag.isLate = true
        return [tag]
    }

    /// `day` in a few words by how near it is to `today`: "Today", "Yesterday", its weekday over
    /// the next six days ("Wed"), and otherwise its month and day ("Nov 18"), with the year when
    /// it's in another, named in `calendar` and its time zone.
    public static func near(_ day: LocalDate, today: LocalDate, calendar: Calendar = .current) -> String {
        let date = day.date(in: calendar, hour: 12)
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        switch today.days(to: day) {
        case 0: return "Today"
        case -1: return "Yesterday"
        case 1...6: return date.formatted(style.weekday(.abbreviated))
        default:
            let monthDay = style.month(.abbreviated).day()
            return date.formatted(day.year == today.year ? monthDay : monthDay.year())
        }
    }

    public var marks: [RowTag] { marks(compact: false) }

    /// The marks in short, as a tile shows them: how many attachments it has as a count, in words
    /// in its help tag.
    public var compactMarks: [RowTag] { marks(compact: true) }

    private func marks(compact: Bool) -> [RowTag] {
        var tags: [RowTag] = []
        if let count = item.attachments?.count, count > 0 {
            let words = count == 1 ? "1 attachment" : "\(count) attachments"
            tags.append(compact ? RowTag("\(count)", symbol: "paperclip", spoken: words, help: words) : RowTag(words, symbol: "paperclip"))
        }
        return tags
    }

    /// "No Next Action" for a task with subtasks, none of them a next step.
    public var project: [RowTag] {
        item.isStalled(today: today) ? [RowTag("No Next Action", symbol: "exclamationmark.circle")] : []
    }

    /// How many of the item's subtasks are done, of how many: "2/5"; for a note, how many notes
    /// are under it. Nil when it has none.
    public var subtasks: RowTag? {
        item.subItemCount.map { count in
            if !item.takesDone {
                let words = count.total == 1 ? "1 note" : "\(count.total) notes"
                return RowTag("\(count.total)", symbol: "doc.on.doc", spoken: words, help: words)
            }
            let noun = count.total == 1 ? "subtask" : "subtasks"
            return RowTag("\(count.done)/\(count.total)", symbol: "checklist", spoken: "\(count.done) of \(count.total) \(noun) done")
        }
    }

    /// For an item in the trash, the list Put Back returns it to: "From Someday".
    public var trashedFrom: [RowTag] {
        guard item.isTrashed else { return [] }
        let list = TrashList.destination(of: item).listName
        return [RowTag("From \(list)", symbol: "arrow.uturn.backward", spoken: "trashed from \(list)")]
    }

    /// Everything but the area in one line: "Kitchen refit · due Fri, Nov 6 · Calls".
    public var text: String {
        let order: [ItemField] = [
            .project, .fromMeeting, .raiseAt, .scheduled, .due, .hideUntil, .repeats, .meeting, .contexts, .promisedTo, .waitingFor, .followUp,
        ]
        return (order.flatMap(tags) + project + [subtasks].compactMap(\.self) + marks + trashedFrom).map(\.spoken).joined(separator: " · ")
    }
}

/// Which details an item's row shows.
public enum RowTags {
    /// The details `details`' row shows, in order: each that's set, or every one the item can
    /// have with `showsEmpty`. Hide Until shows only out of a list or while hidden items are
    /// shown, only the details the item's inspector offers (`Item.inspectableFields`), and the area
    /// only when the lists aren't narrowed to one. A row nested under another (`above`) leaves out what's the
    /// same as it, and the task it's under.
    public static func fields(
        of details: ItemDetails, showsEmpty: Bool, inList: Bool = true, nestedUnder above: ItemDetails? = nil, showsHidden: Bool,
        narrowedToArea: Bool
    ) -> [ItemField] {
        let item = details.item
        return ItemField.allCases.filter { field in
            if !item.inspectableFields.contains(field) { return false }
            if field == .hideUntil, showsEmpty || (inList && !showsHidden) { return false }
            if let above, field == .project, above.item.id == item.parent?.id { return false }
            if let above, field != .project, details.tags(field).map(\.text) == above.tags(field).map(\.text) { return false }
            return showsEmpty || (!details.tags(field).isEmpty && !(inList && field == .area && narrowedToArea))
        }
    }
}

extension ItemField {
    /// What an empty field is called in its row.
    public var placeholder: String {
        switch self {
        case .due: "Due"
        case .scheduled: "Scheduled"
        case .followUp: "Follow-Up"
        case .hideUntil: "Hide Until"
        case .repeats: "Repeat"
        case .meeting: "Event"
        case .project: "Under"
        case .fromMeeting: "From"
        case .raiseAt: "Raise At"
        case .contexts: "Contexts"
        case .waitingFor: "Waiting For"
        case .promisedTo: "For"
        case .area: "Area"
        case .timeEstimate: "Time"
        case .energy: "Energy"
        }
    }

    /// The symbol for a day that's `overdue`: its own shape, so the state shows without its colour.
    public func symbol(overdue: Bool) -> String {
        guard overdue else { return symbol }
        switch self {
        case .scheduled: return "calendar.badge.exclamationmark"
        case .due: return "flag.fill"
        default: return symbol
        }
    }

    public var symbol: String {
        switch self {
        case .due: "flag"
        case .scheduled: "calendar"
        case .followUp: "bell"
        case .hideUntil: "eye.slash"
        case .repeats: "repeat"
        case .meeting: "calendar.badge.clock"
        case .project: "folder"
        case .fromMeeting: "person.2"
        case .raiseAt: "text.bubble"
        case .contexts: "at"
        case .waitingFor: "hourglass"
        case .promisedTo: "person"
        case .area: "circle.grid.2x2"
        case .timeEstimate: "stopwatch"
        case .energy: "bolt"
        }
    }
}

extension Bucket {
    /// The name of the list its items are in.
    public var listName: String { title }
}
