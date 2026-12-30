import Foundation

/// What an item's row shows, as plain values: its title and state, the details it shows with their
/// tags, its marks, the tags set apart, and any part of its notes the list shows.
public struct RowValue: Equatable, Sendable {
    /// A detail the row shows, with its tags.
    public struct Detail: Equatable, Sendable {
        public let field: ItemField
        public let tags: [RowTag]
    }

    public let id: UUID
    /// The item's title, or "Untitled".
    public let title: String
    public let isUntitled: Bool
    /// Whether it's a task with subtasks, whose title is set apart.
    public let isProject: Bool
    /// Whether its circle can be ticked: a note in Reference's can't.
    public let takesDone: Bool
    public let isDone: Bool
    /// In a meeting's To Raise list, whether it's been raised at that meeting; nil in any other
    /// list.
    public let raised: Bool?
    /// Whether it's hidden today, shown only while hidden items are.
    public let isHidden: Bool
    /// Whether its due date has passed, which its whole row shows.
    public let isOverdue: Bool
    /// Whether the day it was scheduled for has passed with it not done, which its row shows too.
    public let isLate: Bool
    /// Whether the list shows it lighter, as a step that waits its turn.
    public let isDimmed: Bool
    public let isSubItem: Bool
    public let depth: Int
    /// How many of its subtasks are done: "2/5".
    public let subtasks: RowTag?
    public internal(set) var details: [Detail]
    /// Details a row shows on its title's line, before the title and after it (`onRow(_:)`): none
    /// until the row is arranged for a list.
    public internal(set) var beforeTitle: [Detail] = []
    public internal(set) var afterTitle: [Detail] = []
    /// Attachments: a symbol alone in a list, and a count on a tile.
    public let marks: [RowTag]
    /// Set apart after the rest: "No Next Action", and where a trashed item came from.
    public let apart: [RowTag]
    /// What the list shows of its notes, as search does: none in other lists.
    public let excerpt: String
    /// How long it's been in the list, where the list shows it.
    public let age: String?
    /// The task it's under, which a tile shows as a line of its own rather than a tag.
    public let task: String?

    /// `details`' row, nested under `above` when it is, as a list shows it while hidden items are
    /// shown or not and the lists are narrowed to an area or not. `excerpt` is the part of its
    /// notes the list shows. `raised` is whether it's been raised, for a row of a meeting's To Raise
    /// list. For a tile in an Overview column, `tile` is the column, and the details are as it
    /// shows them (`TileDetails`).
    public init(
        _ details: ItemDetails, above: ItemDetails? = nil, isSubItem: Bool = false, depth: Int = 0, isDimmed: Bool = false, age: String? = nil,
        excerpt: String? = nil, raised: Bool? = nil, showsHidden: Bool, narrowedToArea: Bool, tile: OverviewColumn? = nil
    ) {
        let item = details.item
        id = item.id
        title = item.displayTitle
        isUntitled = item.title.isEmpty
        isProject = item.isProject
        takesDone = item.takesDone
        isDone = item.isDone
        self.raised = raised
        isHidden = item.isHidden(today: details.today)
        isOverdue = item.isOverdue(.due, today: details.today)
        isLate = item.isOverdue(.scheduled, today: details.today)
        self.isDimmed = isDimmed
        self.isSubItem = isSubItem
        self.depth = depth
        subtasks = details.subtasks
        let shown = RowTags.fields(of: details, showsEmpty: false, nestedUnder: above, showsHidden: showsHidden, narrowedToArea: narrowedToArea)
            .map { Detail(field: $0, tags: details.rowTags($0)) }
        if let tile {
            self.details = TileDetails.arranged(shown, of: item, in: tile, today: details.today)
            task = shown.contains { $0.field == .project } ? item.project?.displayTitle : nil
        } else {
            self.details = shown
            task = nil
        }
        marks = tile == nil ? details.marks : details.compactMarks
        apart = details.project + details.trashedFrom
        self.excerpt = excerpt ?? ""
        self.age = age
    }
}
