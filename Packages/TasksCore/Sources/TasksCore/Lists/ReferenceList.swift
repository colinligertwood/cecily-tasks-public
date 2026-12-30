import Foundation

/// Reference's items in one area and project.
public struct ReferenceGroup: Identifiable {
    /// Nil for those in no area.
    public let area: Area?
    /// Nil for those in no project.
    public let project: Item?
    public let items: [Item]

    public var id: String { "\(area.map { "area-\($0.id)" } ?? "no-area")/\(project.map { "project-\($0.id)" } ?? "no-project")" }
}

public enum ReferenceList {
    /// Reference's items: those in it, open or done, but not dropped or in the Trash.
    public static let items = #Predicate<Item> { $0.bucketRaw == "reference" && $0.statusRaw != "dropped" && $0.trashedAt == nil }

    /// The open notes: what calendar events and meetings are linked to.
    public static let openNotes = #Predicate<Item> { $0.bucketRaw == "reference" && $0.statusRaw == "open" && $0.trashedAt == nil }

    /// Reference on `today`: items filed in Reference, open or done since `doneSince` and not
    /// hidden. They're grouped by area, in the
    /// areas' order with no area last, then by project, those in no project first and then the
    /// projects in their order. An item is in its own area, or its project's when it has none.
    /// An item under another that's shown is left to show under it. Each group is in the list's
    /// order. Meetings are left out, as Meetings shows them, unless `meetings`, which gives only
    /// them.
    public static func groups(_ items: [Item], today: LocalDate, doneSince: Date?, showsHidden: Bool = false, meetings: Bool = false)
        -> [ReferenceGroup]
    {
        let shown = items.filter {
            $0.list == .reference && $0.isMeeting == meetings && $0.isListed(today: today, doneSince: doneSince, showsHidden: showsHidden)
        }
        .sorted(by: Item.inListOrder)
        let ids = Set(shown.map(\.id))
        let grouped = shown.filter { item in item.parent.map { !ids.contains($0.id) } ?? true }
        return Area.group(grouped) { $0.area ?? $0.project?.area }.flatMap { area, items in
            var byProject: [UUID: (project: Item, items: [Item])] = [:]
            var none: [Item] = []
            for item in items {
                if let project = item.project {
                    byProject[project.id, default: (project, [])].items.append(item)
                } else {
                    none.append(item)
                }
            }
            let projects = byProject.values
                .sorted { Item.inListOrder($0.project, $1.project) }
                .map { ReferenceGroup(area: area, project: $0.project, items: $0.items) }
            return none.isEmpty ? projects : [ReferenceGroup(area: area, project: nil, items: none)] + projects
        }
    }
}
