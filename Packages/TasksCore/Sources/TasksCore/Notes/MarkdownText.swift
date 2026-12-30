import Foundation

/// Notes' Markdown, as one line of plain text for a row's preview and for search: the words,
/// without the symbols that format them.
public enum MarkdownText {
    /// `markdown` with its lines joined by spaces, and without list and task markers, heading and
    /// quote marks, emphasis, code marks, and links' addresses (a link's text stays, and an
    /// autolink's address).
    public static func plain(_ markdown: String) -> String {
        markdown.split(whereSeparator: \.isNewline)
            .map { plainLine(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// A line without its marks. Each mark's pattern is tried only when the line has the
    /// characters it starts with.
    private static func plainLine(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else { return text }
        if first == "#" { text = text.replacing(/^#{1,6}\s+/, with: "") }
        if text.first == ">" { text = text.replacing(/^(>\s?)+/, with: "") }
        if let start = text.first, "-*+".contains(start) || start.isNumber {
            text = text.replacing(/^([-*+]|\d+[.)])\s+(\[[ xX]\]\s+)?/, with: "")
        }
        if text.contains("](") { text = text.replacing(/!?\[([^\]]*)\]\([^)]*\)/) { String($0.output.1) } }
        if text.contains("<") { text = text.replacing(/<((?:https?|mailto):[^>\s]+)>/) { String($0.output.1) } }
        if text.contains("*") || text.contains("_") {
            text = text.replacing(/(\*\*|__)(.+?)\1/) { String($0.output.2) }
            text = text.replacing(/(^|[^\w*])[*_]([^\s*_](?:[^*_]*[^\s*_])?)[*_](?![\w*])/) { String($0.output.1) + String($0.output.2) }
        }
        if text.contains("~~") { text = text.replacing(/~~(.+?)~~/) { String($0.output.1) } }
        if text.contains("`") { text = text.replacing(/`([^`]*)`/) { String($0.output.1) } }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
