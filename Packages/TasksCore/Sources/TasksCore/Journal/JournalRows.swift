import Foundation

/// Whose journal it is: a day's or several days', or an item's; or every day's lines with the words
/// of a filter.
public enum JournalKind: Hashable, Sendable {
    case days(DayRun)
    case item(UUID)
    case words(String)

    /// The item whose journal it is; nil for days'.
    public var owner: UUID? {
        if case .item(let id) = self { id } else { nil }
    }
}

/// One row of a journal as it's shown: a day's heading in a journal of several, a written entry (on a
/// day's page under its item's title when it's the first about the item), what was changed in an
/// item on a day, or several items' groups changed alike, as one line.
public struct JournalRow: Hashable, Sendable, Identifiable {
    public enum Content: Hashable, Sendable {
        case day(LocalDate)
        case written(id: UUID, at: Date, text: String, heading: JournalGroup?)
        case changes(JournalGroup, showsTitle: Bool)
        case several([JournalGroup])
    }

    public let content: Content
    /// Whether it starts something new, with room above it.
    public let hasRoomAbove: Bool
    /// Whether it ends something, with room below it: the last row, and one before a row with room
    /// above it.
    public internal(set) var hasRoomBelow: Bool

    public init(content: Content, hasRoomAbove: Bool, hasRoomBelow: Bool = true) {
        self.content = content
        self.hasRoomAbove = hasRoomAbove
        self.hasRoomBelow = hasRoomBelow
    }

    public var id: String {
        switch content {
        case .day(let day): "day \(day)"
        case .written(let id, _, _, _): id.uuidString
        case .changes(let group, _): "changes \(group.id)"
        case .several(let groups): "several " + groups.map(\.id).joined(separator: " ")
        }
    }

    /// The written entry it is.
    public var writtenID: UUID? {
        if case .written(let id, _, _, _) = content { id } else { nil }
    }

    /// Whether it can be selected: anything but a day's heading.
    public var isSelectable: Bool {
        if case .day = content { false } else { true }
    }

    /// The items it's about.
    public var groups: [JournalGroup] {
        switch content {
        case .day: []
        case .written(_, _, _, let heading): heading.map { [$0] } ?? []
        case .changes(let group, _): [group]
        case .several(let groups): groups
        }
    }

    /// When it happened; nil for a day's heading.
    public var at: Date? {
        switch content {
        case .day: nil
        case .written(_, let at, _, _): at
        case .changes(let group, _): group.last
        case .several(let groups): groups.map(\.last).max()
        }
    }

    /// The rows of a journal, from its lines (`Journal.days`, `Journal.item`) and its items' days,
    /// in time order. A day's: the entries written about the day itself and each item's group,
    /// under its title, with groups changed alike as one row (`JournalDigest.lines`). An item's:
    /// its groups, each under its day. A group's written entries come first, then its changes.
    /// A row has room below it where the next starts something new, and at the end.
    public static func rows(_ lines: [JournalLine], history: [ItemDay], kind: JournalKind) -> [JournalRow] {
        let digest = JournalDigest.groups(lines, history: history, owner: kind.owner)
        let headed = kind.owner == nil
        var parts: [(at: Date, rows: [JournalRow])] = []
        switch kind {
        case .days, .words:
            for line in digest.days {
                if case .written(let id, let text) = line.content {
                    parts.append((line.at, [JournalRow(content: .written(id: id, at: line.at, text: text, heading: nil), hasRoomAbove: true)]))
                }
            }
            for line in JournalDigest.lines(digest.groups) {
                switch line {
                case .several(let groups):
                    parts.append((groups.map(\.last).max() ?? .distantPast, [JournalRow(content: .several(groups), hasRoomAbove: true)]))
                case .one(let group):
                    parts.append((group.last, rows(of: group, headed: headed)))
                }
            }
        case .item:
            parts = digest.groups.map { ($0.last, rows(of: $0, headed: headed)) }
        }
        var rows = parts.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.flatMap(\.element.rows)
        for index in rows.indices {
            rows[index].hasRoomBelow = index + 1 == rows.count || rows[index + 1].hasRoomAbove
        }
        return rows
    }

    /// The rows of `days`, in their order, each day's under its name, its lines as a day's journal
    /// shows them.
    public static func rows(of days: [JournalDayLines]) -> [JournalRow] {
        var rows: [JournalRow] = []
        for found in days {
            rows.append(JournalRow(content: .day(found.day), hasRoomAbove: true))
            rows += self.rows(found.lines, history: found.history, kind: .words(""))
        }
        for index in rows.indices {
            rows[index].hasRoomBelow = index + 1 == rows.count || rows[index + 1].hasRoomAbove
        }
        return rows
    }

    /// One item's group: in an item's journal under its day, or on a day's page under its title;
    /// what was written about it, then its changes.
    private static func rows(of group: JournalGroup, headed: Bool) -> [JournalRow] {
        var rows: [JournalRow] = headed ? [] : [JournalRow(content: .day(group.day), hasRoomAbove: true)]
        guard !group.isQuiet else {
            return rows + [JournalRow(content: .changes(group, showsTitle: headed), hasRoomAbove: headed)]
        }
        var roomAbove = headed
        for (index, entry) in group.written.enumerated() {
            let heading = headed && index == 0 ? group : nil
            rows.append(JournalRow(content: .written(id: entry.id, at: entry.at, text: entry.text, heading: heading), hasRoomAbove: roomAbove))
            roomAbove = false
        }
        if group.hasChanges {
            rows.append(JournalRow(content: .changes(group, showsTitle: headed && group.written.isEmpty), hasRoomAbove: roomAbove))
        }
        return rows
    }

    /// The row as plain text, for copying: its time, then what it says, a written entry as typed.
    public func text(words: JournalWords) -> String {
        let said: String
        switch content {
        case .day(let day):
            return words.said(day)
        case .written(_, _, let text, let heading):
            said = [heading.map(Self.titleLine), text].compactMap(\.self).joined(separator: "\n")
        case .changes(let group, let showsTitle):
            var lines = showsTitle ? [Self.titleLine(group)] : []
            lines += group.added.map { "+ \($0)" }
            if let counts = words.notesCounts(notShown: 0, takenOut: group.removed, afterLines: !group.added.isEmpty) { lines.append(counts) }
            let told = words.told(group)
            if !told.isEmpty { lines.append(told.joined(separator: " ")) }
            if let also = words.also(group.mundane, alone: group.isQuiet) { lines.append(also) }
            said = lines.joined(separator: "\n")
        case .several(let groups):
            said = String(words.several(groups).characters)
        }
        let time = at.map { words.time($0) } ?? ""
        return "\(time)  \(said)"
    }

    private static func titleLine(_ group: JournalGroup) -> String {
        [group.displayTitle, group.place].compactMap(\.self).joined(separator: ", ")
    }
}

extension JournalGroup {
    /// Its title, or "Untitled" when it has none.
    public var displayTitle: String { title.isEmpty ? "Untitled" : title }

    /// Whether anything but what was written is said about it: its notes, changes or subtasks.
    public var hasChanges: Bool {
        !added.isEmpty || removed > 0 || !changes.isEmpty || !subtasks.isEmpty || !mundane.isEmpty
    }
}

extension JournalWords {
    /// The changes that matter in `group`, said, then its subtasks', a line for each way they
    /// changed.
    public func told(_ group: JournalGroup) -> [String] {
        var order: [ItemDay.Change] = []
        for subtask in group.subtasks where !order.contains(subtask.change) { order.append(subtask.change) }
        let subtasks = order.map { change in self.subtasks(group.subtasks.filter { $0.change == change }.map(\.title), change) }
        return group.changes.map { sentence($0.change, $0.value) } + subtasks
    }

    /// Several items' groups as one line: what was done to them, as it was set, and their titles,
    /// each a link that opens it unless it's gone, the first five named and the rest counted:
    /// "Moved to the Trash: Call the dentist, Order ink, and 6 more."; "Changed: …" for small
    /// changes.
    public func several(_ groups: [JournalGroup]) -> AttributedString {
        let said =
            groups.allSatisfy(\.isQuiet)
            ? "Changed"
            : (groups.first?.changes ?? []).map { sentence($0.change, $0.value.map { JournalChange(now: $0.now) }) }
                .joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let named = groups.prefix(groups.count > 6 ? 5 : groups.count)
        var parts: [AttributedString] = named.map(Self.title)
        if groups.count > named.count { parts.append(AttributedString("\(groups.count - named.count) more")) }
        var line = AttributedString("\(said): ")
        for (index, part) in parts.enumerated() {
            if index > 0 { line += AttributedString(parts.count == 2 ? " and " : index == parts.count - 1 ? ", and " : ", ") }
            line += part
        }
        line += AttributedString(".")
        return line
    }

    /// The item's title, a link that opens it, unless it's gone.
    public static func title(_ group: JournalGroup) -> AttributedString {
        var title = AttributedString(group.displayTitle)
        if !group.isGone { title.link = URL(string: NoteLink.item(group.itemID).url) }
        return title
    }

    /// How many lines added to the notes aren't shown and how many were taken out: "and 11 more
    /// lines, and 1 line taken out", after lines shown, or "1 line taken out" alone; nil for none.
    public func notesCounts(notShown: Int, takenOut: Int, afterLines: Bool) -> String? {
        let more = notShown > 0 ? moreLines(notShown) : nil
        let out = takenOut > 0 ? (afterLines ? linesTakenOut(takenOut) : (takenOut == 1 ? "1 line taken out" : "\(takenOut) lines taken out")) : nil
        let counts = [more, out].compactMap(\.self)
        return counts.isEmpty ? nil : counts.joined(separator: ", ")
    }
}
