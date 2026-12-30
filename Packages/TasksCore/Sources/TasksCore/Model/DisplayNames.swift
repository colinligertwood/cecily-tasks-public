import Foundation

extension Item {
    /// Its title, or "Untitled" when it has none.
    public var displayTitle: String { title.isEmpty ? "Untitled" : title }
}

extension Area {
    /// Its name, or "Untitled" when it has none.
    public var displayName: String { name.isEmpty ? "Untitled" : name }
}

extension TimeEstimate {
    /// As a tag: "15 min".
    public var name: String {
        switch self {
        case .fiveMinutes: "5 min"
        case .fifteenMinutes: "15 min"
        case .thirtyMinutes: "30 min"
        case .oneHour: "1 hour"
        case .twoHoursOrMore: "2 hours+"
        }
    }

    /// In a menu: "15 Minutes".
    public var longName: String {
        switch self {
        case .fiveMinutes: "5 Minutes"
        case .fifteenMinutes: "15 Minutes"
        case .thirtyMinutes: "30 Minutes"
        case .oneHour: "1 Hour"
        case .twoHoursOrMore: "2 Hours or More"
        }
    }
}

extension Energy {
    public var name: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

extension Item {
    /// What making a new item under it is called: New Task for a meeting, whose new items are
    /// tasks from it, New Note for a note, and otherwise New Subtask.
    public var newSubItemTitle: String { isMeeting ? "New Task" : takesDone ? "New Subtask" : "New Note" }
}

extension Area {
    /// What a list calls the items in no area.
    public static let noneName = "No Area"
}
