import Foundation

extension CaptureDraft {
    /// Whether it has anything besides its title.
    public var hasDetails: Bool {
        project != nil || !meetings.isEmpty || !contexts.isEmpty || dueDate != nil || scheduledDate != nil || repeatRule != nil
    }

    /// "Call the builder: Kitchen refit · Calls · due 23 Oct · every 2 weeks".
    public var summary: String {
        var parts: [String] = []
        if let project { parts.append(project) }
        parts += meetings
        parts += contexts
        if let dueDate { parts.append("due " + Self.format(dueDate)) }
        if let scheduledDate { parts.append("on " + Self.format(scheduledDate)) }
        if let repeatText { parts.append(repeatText.lowercased()) }
        return "\(title.isEmpty ? "Untitled" : title): " + parts.joined(separator: " · ")
    }

    /// A day as a row's tag shows it: "Fri, Nov 6".
    public static func format(_ day: LocalDate) -> String {
        day.date(in: .current, hour: 12).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
