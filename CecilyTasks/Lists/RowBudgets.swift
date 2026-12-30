import TasksCore

extension Page {
    /// The details its rows show, on one line: planned work's on Agenda and Waiting, what's still
    /// to plan's on the Inbox, Tasks and Someday, and reference's on Notes and Meetings, leaving out
    /// what the page's headings say, by `grouping` on the lists still to plan; and on the Trash,
    /// each item's by the list it came from. The Overview's tiles and the Journal have none.
    func rowBudgets(groupedBy grouping: ActionsGrouping? = nil) -> RowBudgets? {
        switch self {
        case .overview, .journal: nil
        case .agenda: .every(.planned)
        case .waiting: .every(.planned.leaving(.waitingFor))
        case .inbox, .someday, .actions: .every(grouping?.field.map { RowBudget.toPlan.leaving($0) } ?? .toPlan)
        case .reference, .meetings: .every(.reference)
        case .trash: .byList
        }
    }
}

extension ActionsGrouping {
    /// The detail a list's headings name when it's grouped this way.
    fileprivate var field: ItemField? {
        switch self {
        case .context: .contexts
        case .project: .project
        case .area: .area
        case .person: .promisedTo
        case .none: nil
        }
    }
}
