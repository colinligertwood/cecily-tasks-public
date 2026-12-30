import SwiftData
import SwiftUI
import TasksCore

extension Bucket {
    /// The lists an item can be put in by choosing one: every list but the Trash.
    static let choosable: [Bucket] = [.inbox, .action, .waiting, .someday, .reference]
}

extension AppModel {
    /// The window's subtitle for a list: the area the lists are narrowed to, if they are, what the
    /// filters narrow it to when it's `filtered`, and `extra`, apart by dots.
    func listSubtitle(_ extra: String = "", filtered: Bool = false) -> String {
        let name = area.flatMap { id in
            try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == id })).first?.displayName
        }
        return [name ?? "", filtered ? actionsFilterSummary : "", extra].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A SwiftUI page's window subtitle for a list (`AppModel.listSubtitle(_:)`).
private struct ListSubtitle: ViewModifier {
    let extra: String
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.navigationSubtitle(model.listSubtitle(extra))
    }
}

extension View {
    func listSubtitle(_ extra: String = "") -> some View {
        modifier(ListSubtitle(extra: extra))
    }
}
