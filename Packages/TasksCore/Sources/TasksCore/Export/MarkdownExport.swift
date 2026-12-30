import Foundation
import SwiftData

/// Items as Markdown, to read elsewhere: an item's title as a heading, its details as a short
/// list, its subtasks as a checklist, then its notes, and for one item by itself, its journal. A list is its open items the same way under
/// the list's name, and a copy is the items chosen from a list the same way.
public enum MarkdownExport {
    /// One item, with its title as the top heading, and its journal after its notes.
    public static func markdown(for item: Item, calendar: Calendar = .current, locale: Locale = .current) -> String {
        [section(item, level: 1, calendar: calendar), journal(of: item, calendar: calendar, locale: locale)].compactMap(\.self)
            .joined(separator: "\n\n")
    }

    /// The item's journal under its own heading, oldest first, each day under its date and each
    /// line after its time, in bold: what was written, as it was written, and what changed, with
    /// the lines added to and taken out of the notes quoted under it. Nil when there's nothing in
    /// it.
    static func journal(of item: Item, calendar: Calendar, locale: Locale) -> String? {
        guard let context = item.modelContext else { return nil }
        let id: UUID? = item.id
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.itemID == id || $0.taskID == id }))) ?? []
        let history = (try? context.fetch(FetchDescriptor<ItemDay>(predicate: #Predicate { $0.itemID == id }))) ?? []
        let lines = Journal.item(item.id, entries: entries, history: history)
        guard !lines.isEmpty else { return nil }
        let words = JournalWords(year: .min, calendar: calendar, locale: locale)
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        var parts = ["## Journal"]
        var day: LocalDate?
        for line in lines {
            if line.day != day {
                parts.append("### \(words.said(line.day))")
                day = line.day
            }
            let at = "**\(line.at.formatted(time))**"
            let about = line.itemID == item.id ? "" : "\(line.title): "
            switch line.content {
            case .written(_, let text):
                parts.append("\(at) \(about)\(text.trimmingCharacters(in: .whitespacesAndNewlines))")
            case .logged(let changes, let values, let notes):
                var text = "\(at) \(about)\(words.sentences(changes, values).joined(separator: " "))"
                if let notes {
                    let quoted = notes.whole.map { [$0] } ?? notes.lines.map { ($0.kind == .added ? "+ " : "− ") + $0.text }
                    text += "\n\n" + quoted.flatMap { $0.components(separatedBy: .newlines) }.map { "> \($0)" }.joined(separator: "\n")
                }
                parts.append(text)
            }
        }
        return parts.joined(separator: "\n\n")
    }

    /// The open items of a list, under its name.
    public static func markdown(list title: String, items: [Item], calendar: Calendar = .current) -> String {
        var parts = ["# \(title)"]
        parts += topLevel(items).map { section($0, level: 2, calendar: calendar) }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// Items chosen from a list, under the list's name, in the order given. An item under another
    /// of `items`, at any level, is in that item's checklist rather than by itself, and nothing
    /// is copied twice, even where items are each other's subtasks.
    public static func markdown(copying items: [Item], from list: String, calendar: Calendar = .current) -> String {
        let ids = Set(items.map(\.id))
        var copied: Set<UUID> = []
        var parts = ["# \(list)"]
        for item in items where !copied.contains(item.id) && !isListed(item, underAnyOf: ids) {
            copied.formUnion(subtree(of: item))
            parts.append(section(item, level: 2, calendar: calendar))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// An item's open subtasks as a checklist, the subtasks' own open subtasks indented under them.
    /// Empty for a note, whose sub-notes aren't to be done.
    public static func openSubtasks(of item: Item) -> String {
        guard item.takesDone else { return "" }
        return checklist(item, depth: 0, openOnly: true, seen: [item.id]).joined(separator: "\n")
    }

    /// A file name for `title`, safe for any file system.
    public static func filename(for title: String) -> String {
        let name = FullExport.safeFilename(title.trimmingCharacters(in: .whitespacesAndNewlines))
        return (name == "file" ? "Untitled" : name) + ".md"
    }

    /// The full export's Markdown files, by their paths in the export's folder: one for each list
    /// but the Trash, and one for each area, in `Areas/`, with its items by list.
    static func files(_ context: ModelContext, calendar: Calendar) throws -> [String: String] {
        let items = try context.fetch(FetchDescriptor<Item>()).filter { $0.status == .open }
        var files: [String: String] = [:]
        for bucket in Bucket.allCases where bucket != .trash {
            files[filename(for: bucket.title)] = markdown(
                list: bucket.title, items: items.filter { $0.list == bucket }, calendar: calendar)
        }
        for area in try context.fetch(FetchDescriptor<Area>()) {
            var parts = ["# \(area.name)"]
            for bucket in Bucket.allCases where bucket != .trash {
                let inArea = topLevel(items.filter { $0.list == bucket && ($0.area ?? $0.project?.area)?.id == area.id })
                guard !inArea.isEmpty else { continue }
                parts.append("## \(bucket.title)")
                parts += inArea.map { section($0, level: 3, calendar: calendar) }
            }
            var path = "Areas/" + filename(for: area.name)
            if files[path] != nil { path = "Areas/" + filename(for: "\(area.name) \(area.recordName.prefix(8))") }
            files[path] = parts.joined(separator: "\n\n") + "\n"
        }
        return files
    }

    /// The items not under another of `items`, in their order.
    private static func topLevel(_ items: [Item]) -> [Item] {
        let ids = Set(items.map(\.id))
        return items.filter { $0.parent.map { !ids.contains($0.id) } ?? true }.sorted(by: inOrder)
    }

    /// Whether `item` is in the checklist of one of `ids` above it: an item that isn't, at any
    /// level, under `item` itself.
    private static func isListed(_ item: Item, underAnyOf ids: Set<UUID>) -> Bool {
        let below = subtree(of: item)
        var seen: Set<UUID> = [item.id]
        var child = item
        while isChecklisted(child, openOnly: false), let parent = child.parent, seen.insert(parent.id).inserted {
            if ids.contains(parent.id), !below.contains(parent.id) { return true }
            child = parent
        }
        return false
    }

    /// `item` and everything in its checklist.
    private static func subtree(of item: Item) -> Set<UUID> {
        var seen: Set<UUID> = []
        var next = [item]
        while let current = next.popLast() {
            guard seen.insert(current.id).inserted else { continue }
            next += (current.children ?? []).filter { isChecklisted($0, openOnly: false) }
        }
        return seen
    }

    private static func isChecklisted(_ item: Item, openOnly: Bool) -> Bool {
        !item.isTrashed && item.status != .dropped && (!openOnly || item.status == .open)
    }

    private static func inOrder(_ a: Item, _ b: Item) -> Bool {
        (a.sortOrder, a.createdAt) < (b.sortOrder, b.createdAt)
    }

    private static func section(_ item: Item, level: Int, calendar: Calendar) -> String {
        let title = item.displayTitle
        var parts = [String(repeating: "#", count: level) + " " + title]
        let details = details(of: item, calendar: calendar)
        if !details.isEmpty { parts.append(details.map { "- \($0)" }.joined(separator: "\n")) }
        let subtasks = checklist(item, depth: 0, openOnly: false, seen: [item.id])
        if !subtasks.isEmpty { parts.append(subtasks.joined(separator: "\n")) }
        let notes = item.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { parts.append(notes) }
        return parts.joined(separator: "\n\n")
    }

    private static func details(of item: Item, calendar: Calendar) -> [String] {
        var details: [String] = []
        if item.isDone, let completed = item.completedAt { details.append("Done: \(LocalDate(completed, in: calendar))") }
        if let area = item.area { details.append("Area: \(area.name)") }
        let contexts = (item.contexts ?? []).sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
        if !contexts.isEmpty { details.append("Contexts: \(contexts.joined(separator: ", "))") }
        if !item.promisedTo.isEmpty { details.append("For: \(item.promisedTo.joined(separator: ", "))") }
        if let person = item.waitingOn, !person.isEmpty { details.append("Waiting for: \(person)") }
        if let day = item.day(.followUp) { details.append("Follow up: \(day)") }
        if let day = item.day(.due) { details.append("Due: \(day)") }
        if let day = item.day(.scheduled) {
            let time = item.scheduledTime.map { " " + $0.formatted(Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar)) } ?? ""
            details.append("Scheduled: \(day)\(time)")
        }
        if let day = item.day(.hideUntil) { details.append("Hide until: \(day)") }
        if let estimate = item.timeEstimate { details.append("Time: \(estimate.rawValue)") }
        if let energy = item.energy { details.append("Energy: \(energy.rawValue)") }
        if let repetition = item.repeatRule {
            let text = repetition.naturalText.isEmpty ? ((try? Recurrence(rrule: repetition.rrule))?.summary ?? "Yes") : repetition.naturalText
            details.append("Repeats: \(text)")
        }
        let files = (item.attachments ?? []).sorted { $0.createdAt < $1.createdAt }.map(\.filename)
        if !files.isEmpty { details.append("Attachments: \(files.joined(separator: ", "))") }
        return details
    }

    /// The checklist under `item`, leaving out anything in `seen`, which it's already under.
    private static func checklist(_ item: Item, depth: Int, openOnly: Bool, seen: Set<UUID>) -> [String] {
        let children = (item.children ?? [])
            .filter { isChecklisted($0, openOnly: openOnly) && !seen.contains($0.id) }
            .sorted(by: inOrder)
        let below = seen.union(children.map(\.id))
        return children.flatMap { child in
            let box = !child.takesDone ? "" : child.status == .done ? "[x] " : "[ ] "
            let line = String(repeating: "  ", count: depth) + "- \(box)\(child.title)"
            return [line] + checklist(child, depth: depth + 1, openOnly: openOnly, seen: below)
        }
    }
}
