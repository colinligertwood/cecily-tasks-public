import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A column of the Overview.
enum BoardColumnPlace: Hashable, Identifiable, CaseIterable {
    case items(OverviewColumn)

    static let allCases: [BoardColumnPlace] = OverviewColumn.allCases.map(BoardColumnPlace.items)

    /// The columns by how much they matter to keeping the day on track: what's to be done today,
    /// what could be done next, what's come in, what others are doing, and what's been done.
    static let byImportance: [BoardColumnPlace] = [.items(.today), .items(.actions), .items(.inbox), .items(.waiting), .items(.doneToday)]

    /// Which of `columns` are open side by side in `width`, in the board's order, and which of
    /// those not `folded` already fold to a strip `strip` wide for room. Each open column is at
    /// least `least` wide, and every column has a line after it. The ones that matter most stay
    /// open, `first` before them when it's given, at least one, at `least` when even one doesn't
    /// fit; each is given the whole points of what the strips leave, up to `most`.
    static func fitting(
        _ columns: [BoardColumnPlace], folded: Set<BoardColumnPlace> = [], first: BoardColumnPlace? = nil, in width: CGFloat,
        least: CGFloat, most: CGFloat, strip: CGFloat
    ) -> (columns: [BoardColumnPlace], folded: Set<BoardColumnPlace>, width: CGFloat) {
        let unfolded = columns.filter { !folded.contains($0) }
        let lead = first.map { unfolded.contains($0) ? [$0] : [] } ?? []
        let ranked = lead + byImportance.filter { unfolded.contains($0) && !lead.contains($0) }
        let strips = { (open: Int) in CGFloat(columns.count - open) * (strip + 1) }
        let count = (1...max(ranked.count, 1)).last { CGFloat($0) * (least + 1) + strips($0) <= width } ?? 1
        let kept = Set(ranked.prefix(count))
        let share = floor((width - strips(kept.count)) / CGFloat(max(kept.count, 1))) - 1
        return (unfolded.filter(kept.contains), Set(unfolded.filter { !kept.contains($0) }), min(max(share, least), most))
    }

    var id: String { column.rawValue }

    var column: OverviewColumn {
        switch self {
        case .items(let column): column
        }
    }

    var title: String {
        switch self {
        case .items(.inbox): Page.inbox.rawValue
        case .items(.actions): Page.actions.rawValue
        case .items(.today): "Today"
        case .items(.waiting): Page.waiting.rawValue
        case .items(.doneToday): "Done Today"
        }
    }

    /// What a column's heading says of how many it holds, and whether that's more than `limit`:
    /// the count, or "4 of 5" against a limit, and nothing for an empty column with none.
    static func counted(_ count: Int, limit: Int) -> (text: String, isOver: Bool)? {
        if limit > 0 { return ("\(count.formatted()) of \(limit.formatted())", count > limit) }
        return count > 0 ? (count.formatted(), false) : nil
    }

    /// What its + is called: what it adds.
    var newItemName: String {
        switch self {
        case .items(.inbox): "New Item in the Inbox"
        case .items(.actions): "New Task"
        case .items(.today): "New Item for Today"
        case .items(.waiting): "New Item to Wait For"
        case .items(.doneToday): "Add Something Done"
        }
    }

    /// The symbol it's named with: the list's own, Agenda's for Today, and Done's.
    var symbol: String {
        switch self {
        case .items(.inbox): Page.inbox.symbol
        case .items(.actions): Page.actions.symbol
        case .items(.today): Page.agenda.symbol
        case .items(.waiting): Page.waiting.symbol
        case .items(.doneToday): "checkmark.circle"
        }
    }
}

/// Where each item was last shown on the board, so a row a change would move to another column
/// stays in its own while it's selected, or held; and the rows dragged to another column, which
/// don't, until they're there.
@MainActor
final class BoardPlaces {
    var columns: [UUID: OverviewColumn] = [:]
    var moving: [UUID: OverviewColumn] = [:]
    /// How wide the board is, for working out which columns it shows.
    var width: CGFloat = 0
    /// The columns folded to a strip.
    var folded: Set<BoardColumnPlace> = []
    /// The column whose strip was clicked open, before the others when they don't all fit.
    var opened: BoardColumnPlace?
    /// Each tile's age in words, nil when it has none, with what it was worked out from.
    var ages: [UUID: (from: BoardAgeSource, words: String?)] = [:]
}

/// What a tile's age is worked out from: its column, when its item last changed, and the day.
struct BoardAgeSource: Equatable {
    let column: OverviewColumn
    let modifiedAt: Date
    let today: LocalDate
}

/// What the board shows of the items, each in the column `Overview` puts it in, unless it's
/// selected, or held, and was in another column: then it stays there, unless it was dragged to
/// another column and is on its way there.
struct BoardRows {
    static let filter = Timeline.items

    var inbox: [ListRow] = []
    var actions: [ListRow] = []
    var today: [ListRow] = []
    var waiting: [ListRow] = []
    var done: [ListRow] = []
    /// How long each item in the Inbox, Tasks and Waiting has been there, when that's a day or
    /// more and known (`BoardAge`).
    var ages: [UUID: String] = [:]

    init() {}

    @MainActor
    init(_ items: [Item], model: AppModel, places: BoardPlaces) {
        let today = model.today
        let held = model.selection.union(model.hold?.rows ?? [])
        let heldOff = model.hold?.rows ?? []
        let moving = places.moving.filter { held.contains($0.key) }
        var columns: [UUID: OverviewColumn] = [:]
        for item in items {
            let found = Overview.column(of: item, today: today, doneSince: model.boardDoneSince, showsHidden: model.showsHidden)
            let holds = moving[item.id] == nil && held.contains(item.id) && (found != nil || heldOff.contains(item.id))
            let shown = holds ? places.columns[item.id] ?? found : found
            if let shown { columns[item.id] = shown }
        }
        places.columns = columns
        places.moving = moving.filter { columns[$0.key] != $0.value }
        let placed = columns
        let inColumn = { (column: OverviewColumn) in items.filter { placed[$0.id] == column } }
        let area = model.area
        let keepsTop: (Item) -> Bool = { $0.isIn(area: area) }
        let flat = SubtaskRows.flat(today: today, doneSince: model.boardDoneSince)
        func rows(_ items: [Item], _ column: OverviewColumn) -> [ListRow] {
            ListRow.rows(items, subtasks: flat, keepingTop: keepsTop)
        }

        inbox = rows(inColumn(.inbox).sorted(by: Item.inListOrder), .inbox)

        actions = rows(inColumn(.actions).sorted(by: Item.inListOrder), .actions)
        self.today = rows(inColumn(.today).sorted(by: Item.inListOrder), .today)
        waiting = rows(inColumn(.waiting).sorted(by: Item.inListOrder), .waiting)
        done = rows(inColumn(.doneToday).sorted(by: Item.inListOrder), .doneToday)

        // An age is worked out again, from the item's history, only once the item or the day has
        // changed.
        let aging = [OverviewColumn.inbox, .actions, .waiting].flatMap { column in inColumn(column).map { (column, $0) } }
        var known: [UUID: (from: BoardAgeSource, words: String?)] = [:]
        var stale: [(BoardAgeSource, Item)] = []
        for (column, item) in aging {
            let source = BoardAgeSource(column: column, modifiedAt: item.modifiedAt, today: today)
            if let kept = places.ages[item.id], kept.from == source {
                known[item.id] = kept
            } else {
                stale.append((source, item))
            }
        }
        let records = BoardAge.history(of: stale.map(\.1.id), in: model.context)
        for (source, item) in stale {
            let since = BoardAge.since(item, in: source.column, history: records[item.id] ?? [], boundary: model.boundary, calendar: .current)
            known[item.id] = (source, since.flatMap { BoardAge.words(days: $0.days(to: today)) })
        }
        places.ages = known
        ages = known.compactMapValues(\.words)
    }

    /// The rows of `column`.
    func rows(in column: OverviewColumn) -> [ListRow] {
        switch column {
        case .inbox: inbox
        case .actions: actions
        case .today: today
        case .waiting: waiting
        case .doneToday: done
        }
    }

    /// Every item row the board shows.
    var shown: [RowSource] {
        OverviewColumn.allCases.flatMap { column in rows(in: column).map { RowSource(row: $0, age: ages[$0.id], tile: column) } }
    }

    /// A row's content, with its age.
    func content(_ row: ListRow) -> ItemRowContent {
        var content = ItemRowContent(row: row)
        content.age = ages[row.id]
        return content
    }
}
