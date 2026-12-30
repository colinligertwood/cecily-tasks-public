import Foundation

/// Which of a row's details a list shows: those in `fields`, but for those in `left`, which the list
/// says already, as its headings do. A due date that is today or has passed goes before the title,
/// and who it's for after it ("for Alex"), on the title's line; up to `limit` of the rest are on the
/// line under it, in `fields`' order, and then the task it's under, which every list shows. A
/// scheduled day that has passed comes straight after the due date in a list that shows due dates,
/// whether or not the list names scheduled days, and a day that has passed shows even where it's
/// left out.
public struct RowBudget: Hashable, Sendable {
    public let fields: [ItemField]
    public let limit: Int
    public let left: Set<ItemField>

    public init(_ fields: [ItemField], limit: Int = 3, leaving left: Set<ItemField> = []) {
        self.fields = fields
        self.limit = limit
        self.left = left
    }

    /// Every detail, as a list without a budget shows them.
    static let everything = RowBudget(ItemField.allCases, limit: .max)
    /// The details on the title's line, after it: who it's for.
    static let afterTitle: [ItemField] = [.promisedTo]

    /// The details for planned work, as Agenda and Waiting show it: when it's due, who it's waiting
    /// on and who it's for, when it's scheduled, when to follow up, and how it repeats.
    public static let planned = RowBudget([.due, .waitingFor, .promisedTo, .scheduled, .followUp, .repeats])
    /// The details for what still has to be planned, as the Inbox, Tasks and Someday show it: when
    /// it's due, and what chooses it, its time, energy and contexts, then who it's waiting on and
    /// who it's for.
    public static let toPlan = RowBudget([.due, .timeEstimate, .energy, .contexts, .waitingFor, .promisedTo])
    /// The details for reference, as Notes and Meetings show it: a meeting's event.
    public static let reference = RowBudget([.meeting])

    /// The details for an item in `bucket`: planned for Waiting, reference for Reference, and still
    /// to plan for the rest.
    public static func forList(_ bucket: Bucket) -> RowBudget {
        switch bucket {
        case .waiting: planned
        case .reference: reference
        case .inbox, .action, .someday, .trash: toPlan
        }
    }

    /// The same budget leaving out `more` as well.
    public func leaving(_ more: ItemField...) -> RowBudget {
        RowBudget(fields, limit: limit, leaving: left.union(more))
    }

    /// The details of `details`, a row's, that the list shows before its title, on the line under
    /// it, and after its title.
    func arranged(_ details: [RowValue.Detail]) -> (before: [RowValue.Detail], line: [RowValue.Detail], after: [RowValue.Detail]) {
        let before = details.filter { detail in
            detail.field == .due && fields.contains(.due) && detail.tags.contains { $0.isOverdue || $0.isDueToday }
        }
        let after = Self.afterTitle.compactMap { field in details.first { $0.field == field } }
            .filter { detail in fields.contains(detail.field) && !left.contains(detail.field) }
        let moved = Set((before + after).map(\.field))
        let task = details.filter { $0.field == .project }
        return (before, chosen(from: details.filter { !moved.contains($0.field) && $0.field != .project }) + task, after)
    }

    /// The details of `details`, a row's, that the list shows on one line, in the order it shows
    /// them.
    func chosen(from details: [RowValue.Detail]) -> [RowValue.Detail] {
        var order = fields
        let isLate = details.contains { detail in detail.field == .scheduled && detail.tags.contains(where: \.isLate) }
        if isLate, let due = order.firstIndex(of: .due) {
            order.removeAll { $0 == .scheduled }
            order.insert(.scheduled, at: due + 1)
        }
        let hasPassed = { (detail: RowValue.Detail) in detail.tags.contains { $0.isOverdue || $0.isLate } }
        let shown = order.compactMap { field in details.first { $0.field == field } }.filter { !left.contains($0.field) || hasPassed($0) }
        return Array(shown.prefix(limit))
    }
}

/// Which details a list's rows show: one budget for every row, or each item's by the list it's in,
/// or was in before the trash, as search and the trash show items from every list.
public enum RowBudgets: Hashable, Sendable {
    case every(RowBudget)
    case byList

    /// The budget for `item`'s row.
    public func budget(for item: Item) -> RowBudget {
        switch self {
        case .every(let budget): budget
        case .byList: RowBudget.forList(TrashList.destination(of: item))
        }
    }
}

extension RowValue {
    /// The row as a list with `budget` shows it, or a list without one: some of its details
    /// before and after its title, and the rest on the line under it.
    public func onRow(_ budget: RowBudget?) -> RowValue {
        var row = self
        let all = beforeTitle + details + afterTitle
        (row.beforeTitle, row.details, row.afterTitle) = (budget ?? .everything).arranged(all)
        return row
    }
}
