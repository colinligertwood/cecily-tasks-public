import Foundation

/// Which of an open item's parts are folded, kept on the device as their owners' IDs apart by
/// spaces.
public enum FoldedParts {
    /// `ids` with the part owned by `id` folded, or not.
    public static func setting(_ id: UUID, folded: Bool, in ids: String) -> String {
        var kept = ids.split(separator: " ").map(String.init).filter { $0 != id.uuidString }
        if folded { kept.append(id.uuidString) }
        return kept.joined(separator: " ")
    }
}
