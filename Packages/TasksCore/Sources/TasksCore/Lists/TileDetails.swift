import Foundation

/// How a tile on the Overview shows an item's details: in a row's order, leaving out what the
/// column says already. The task it's under is a line of its own rather than a tag, and time and
/// contexts are compact: the time short, with its words in its help tag, and each context a tag of
/// its own, with its own symbol and its name.
public enum TileDetails {
    /// `details`, a row's, for a tile of `item` in `column`: compact, without the task, and
    /// without a scheduled day of today in Today.
    static func arranged(_ details: [RowValue.Detail], of item: Item, in column: OverviewColumn, today: LocalDate) -> [RowValue.Detail] {
        details
            .filter { $0.field != .project && !(column == .today && $0.field == .scheduled && item.day(.scheduled) == today) }
            .map { compact($0, of: item) }
    }

    /// A detail's tags on a tile: time short, and a tag for each context with its name and its own
    /// symbol, or the contexts' when it has none.
    static func compact(_ detail: RowValue.Detail, of item: Item) -> RowValue.Detail {
        let field = detail.field
        switch field {
        case .timeEstimate:
            guard let estimate = item.timeEstimate else { return detail }
            return RowValue.Detail(
                field: field,
                tags: [RowTag(estimate.rawValue, symbol: field.symbol, spoken: "takes " + estimate.name, help: "Takes " + estimate.name)])
        case .contexts:
            let contexts = (item.contexts ?? []).sorted { $0.name < $1.name }
            guard !contexts.isEmpty else { return detail }
            return RowValue.Detail(
                field: field,
                tags: contexts.map { context in
                    RowTag(context.name, symbol: context.symbol.isEmpty ? field.symbol : context.symbol, spoken: context.name)
                })
        default:
            return detail
        }
    }
}
