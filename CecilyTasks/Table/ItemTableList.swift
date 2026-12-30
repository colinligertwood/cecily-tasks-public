import AppKit
import CecilyKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// One part of an item table: its heading, if it has one, and its rows. `dropGroup` is the
/// list's group its items' rows are in; with `dropsBetween` off, rows can't be dropped between
/// them, only onto one. With a `budget`, its rows show its details in place of the table's.
struct ItemTableSection {
    let id: String
    var header: ItemTableHeader?
    let entries: [ItemTableEntry]
    var dropGroup: DropGroup?
    var dropsBetween = true
    var budget: RowBudget?

    init(
        id: String, header: ItemTableHeader? = nil, entries: [ItemTableEntry], dropGroup: DropGroup? = nil, dropsBetween: Bool = true,
        budget: RowBudget? = nil
    ) {
        self.id = id
        self.header = header
        self.entries = entries
        self.dropGroup = dropGroup
        self.dropsBetween = dropsBetween
        self.budget = budget
    }

    /// A part of item rows, each showing what `content` gives for it.
    init(
        id: String, header: ItemTableHeader? = nil, rows: [ListRow], dropGroup: DropGroup? = nil, dropsBetween: Bool = true,
        budget: RowBudget? = nil, content: ((ListRow) -> ItemRowContent)? = nil
    ) {
        self.init(
            id: id, header: header, entries: rows.map { ItemTableEntry(row: $0, content: content?($0)) }, dropGroup: dropGroup,
            dropsBetween: dropsBetween, budget: budget)
    }

    /// The part's item rows.
    var rows: [ListRow] { entries.compactMap(\.listRow) }
}

/// What a row of an item table shows: an item, or a calendar event, on one line when it's given
/// one, and otherwise on two, with its day.
enum ItemTableRow {
    case item(ItemRowContent)
    case event(CalendarEvent, line: EventLine? = nil)
    /// A day's name over its events, which can't be selected.
    case dayLine(String)
}

/// What an event's row of one line shows besides its title and room.
struct EventLine {
    /// When it starts, in a column `timeWidth` wide.
    let time: String
    let timeWidth: CGFloat
    /// How many things there are to raise at its meeting.
    var toRaise = 0
}

/// A row of an item table, selected by `id`.
struct ItemTableEntry {
    let id: UUID
    var listRow: ListRow?
    let row: ItemTableRow

    init(id: UUID, row: ItemTableRow) {
        self.id = id
        self.row = row
    }

    init(row: ListRow, content: ItemRowContent? = nil) {
        id = row.id
        listRow = row
        self.row = .item(content ?? ItemRowContent(row: row))
    }
}

/// What a list does with rows dragged in from another: whether it can take the rows with these
/// IDs, and taking them, dropped at a row of one of its parts, given the part's rows, every part's
/// rows and the part's group; false when it can't.
struct TableDrop {
    let can: ([UUID]) -> Bool
    let take: (_ drags: [ItemsDrag], _ index: Int, _ rows: [ListRow], _ sections: [[ListRow]], _ group: DropGroup?) -> Bool
}

/// What a list of items does with its selection and the keyboard: given to its table by its page
/// (`ListPageController`), an open item's list, or a column of the Overview (`OverviewController`).
struct ItemTableActions {
    /// The context menu for the rows with these IDs.
    var menu: (Set<UUID>) -> [RowMenuItem] = { _ in [] }
    /// Return or a double-click.
    var open: (Set<UUID>) -> Void = { _ in }
    var space: () -> Bool = { false }
    var delete: () -> Void = {}
    var copy: () -> Void = {}
    var clear: () -> Void = {}
    /// An arrow key with its modifiers; false when it isn't one of the list's.
    var arrow: (KeyEquivalent, EventModifiers) -> Bool = { _, _ in false }
}

extension EnvironmentValues {
    @Entry var itemTableActions = ItemTableActions()
}

/// The Mac's list of items, as an `ItemTableController` shows it: an AppKit table, in parts, each
/// under its heading when it has one. Each row is as tall as its content at the table's width,
/// and grows or shrinks as soon as its content does. A row's context menu is the table's own,
/// filled in as it opens for the row clicked, which the table outlines. Its selection is
/// `selection`, which the table changes with `select`. Rows can be dragged onto another row, to
/// go under its item, or between rows, to go there in the list (`AppModel.drop`), and files
/// dropped onto a row are added to its item as attachments. A project's list, given as
/// `project`, takes rows dropped between its rows into it. A list without `drags` takes and gives
/// no drags of rows. A list that doesn't `takeKeyboard` leaves the keyboard where it is when it
/// appears, as in an open item, whose notes have it. With `fitsRows`, it says how tall its rows
/// are, whenever that changes, for a list no taller than them. A list that fills its page,
/// neither tiles nor fitting its rows, is on the page's own background, as wide as it, its rows selected
/// in AppKit's inset style; its rows show the
/// details of `pageBudgets`. How the table is drawn (`tiles`, `margin`,
/// `takesKeyboard`, and whether it fills its page) follows the first list a controller shows.
struct ItemTableList {
    let model: AppModel
    var sections: [ItemTableSection]
    /// What each item's row shows, by item, when the list has worked it out; a row without one
    /// works out its own.
    var values: [UUID: RowValue] = [:]
    var selection: Set<UUID> = []
    var select: (Set<UUID>) -> Void = { _ in }
    var actions = ItemTableActions()
    /// The details a page's rows show, in a list that fills its page.
    var pageBudgets: RowBudgets?
    var project: Item?
    var drags = true
    var takesKeyboard = true
    var fitsRows: ((CGFloat) -> Void)?
    /// In place of the list's own drops, what rows dropped on the line before a row do: given the
    /// drags, the row in the part they go before, and the part's rows. Rows aren't dropped onto
    /// one another then.
    var reorder: (([ItemsDrag], Int, [ListRow]) -> Void)?
    /// Whether `reorder` raises rows dragged in from another list where they're dropped, leaving
    /// them in their own lists, as a meeting's To Raise list does.
    var raisesRows = false
    /// What rows dragged in from another list do when they're dropped between this one's rows,
    /// as a column of the Overview takes them; onto a row, they go under it, as within a list.
    var takesRows: TableDrop?
    /// Whether item rows are drawn as tiles, and rows dropped between them open a gap where
    /// they'll go.
    var tiles = false
    /// The room on each side of a row.
    var margin: CGFloat = Spacing.large
    /// Whether items' titles wrap onto as many lines as they need, the row growing to fit, in
    /// place of being cut short.
    var wrapsTitles = false
    /// A number that, each time it changes, gives the table the keyboard.
    var keyboardRequest = 0

    /// Whether it fills its page: neither tiles nor a list fitting its rows.
    var isPage: Bool { !tiles && fitsRows == nil }
    /// Which details its rows show: the page's, in a list that fills it, and otherwise every one.
    var budgets: RowBudgets? { isPage ? pageBudgets : nil }
    /// The room on each side of a row's content: `margin`, or in a list that fills its page, the
    /// room inside its rows' inset selection.
    var sideRoom: CGFloat { isPage ? Spacing.medium : margin }
}
