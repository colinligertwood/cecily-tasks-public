import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// What an item's row in the Mac's table shows: the item, nested and dimmed as it is in its
/// list, with how long it's gone unchanged in the weekly review, or the part of its notes a
/// search found.
struct ItemRowContent {
    let item: Item
    var isSubItem = false
    var depth = 0
    /// The item of the row it's nested under, whose details it leaves out.
    var nestedUnder: Item?
    var isDimmed = false
    var age: String?
    var excerpt: String?
    /// What its bubble does, in a meeting's To Raise list: marks it raised at that meeting, or not.
    /// A row without one has no bubble.
    var raise: (() -> Void)?
    /// Whether its list has subtasks to show under it, when the list says; a row with none has
    /// its circle in place of the arrow.
    var hasSubtasks: Bool?

    init(row: ListRow) {
        self.init(item: row.item, isSubItem: row.isSubItem, depth: row.depth, nestedUnder: row.under, isDimmed: row.isDimmed)
        hasSubtasks = row.hasSubtasks
    }

    init(
        item: Item, isSubItem: Bool = false, depth: Int = 0, nestedUnder: Item? = nil, isDimmed: Bool = false, age: String? = nil,
        excerpt: String? = nil
    ) {
        self.item = item
        self.isSubItem = isSubItem
        self.depth = depth
        self.nestedUnder = nestedUnder
        self.isDimmed = isDimmed
        self.age = age
        self.excerpt = excerpt
    }
}

/// A heading over a part of the Mac's table: one or more lines, each a name.
struct ItemTableHeader {
    /// Each line's name; a line `isSub` is a heading under the one above it, as a task is under
    /// its area.
    var lines: [(name: String, isSub: Bool)]
    /// A button at its end, such as Show All.
    var action: Action?
    /// Words at its end, when it has no button, such as how much of its part is done.
    var note: String?

    /// A heading's button: its title, and what it does.
    struct Action {
        let title: String
        let run: () -> Void
    }

    init(_ name: String, action: Action? = nil, note: String? = nil) {
        lines = [(name, false)]
        self.action = action
        self.note = note
    }

    init(lines: [(name: String, isSub: Bool)]) {
        self.lines = lines
    }
}
