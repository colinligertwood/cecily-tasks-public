import Foundation
import Markdown

#if os(macOS)
    import AppKit
    typealias NotesFont = NSFont
    typealias NotesColor = NSColor
#else
    import UIKit
    typealias NotesFont = UIFont
    typealias NotesColor = UIColor
#endif

/// The notes' type, the same where they're edited (`MarkdownWebEditor`) and where they're read
/// (`NotesText`): headings no bigger than an item's title, the first two a little larger than the
/// text, the rest its size; all semibold, from the fourth on in grey.
enum NotesStyle {
    /// A first-level heading's size, times the text's.
    static let heading1: CGFloat = 1.1
    /// A second-level heading's size, times the text's.
    static let heading2: CGFloat = 1.05
    /// How far a list or quote is indented, times the text's size, for each level.
    static let indent: CGFloat = 1.4
}

/// Notes' Markdown, GitHub's dialect, as attributed text in the notes' type (`NotesStyle`), with
/// lines kept as typed: headings, emphasis, strong text and struck-through text, code, links,
/// quotes in grey, lists and task boxes indented, tables a row to a line, and a rule. Pictures
/// aren't shown, so nothing is fetched from the network for them.
enum NotesText {
    /// `markdown` in text `size` points, in `color` and, for what's quieter, `secondary`.
    static func attributed(_ markdown: String, size: CGFloat, color: NotesColor, secondary: NotesColor) -> NSAttributedString {
        let document = Document(parsing: markdown, options: [.disableSmartOpts])
        var renderer = Renderer(size: size, color: color, secondary: secondary)
        renderer.blocks(Array(document.children), style: Style(color: color), depth: 0)
        let out = renderer.out
        while out.string.hasSuffix("\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        return out
    }
}

/// How a run of text is set.
private struct Style {
    var color: NotesColor
    var scale: CGFloat = 1
    var isBold = false
    var isItalic = false
    var isCode = false
    var isStruck = false
    var link: URL?
    /// How far its paragraph is indented, in levels, and whether it's a list item's first line,
    /// whose marker hangs before it.
    var indent = 0
    var hangs = false
}

private struct Renderer {
    let size: CGFloat
    let color: NotesColor
    let secondary: NotesColor
    let out = NSMutableAttributedString()

    // MARK: Blocks

    mutating func blocks(_ blocks: [any Markup], style: Style, depth: Int) {
        for block in blocks { self.block(block, style: style, depth: depth) }
    }

    mutating func block(_ block: any Markup, style: Style, depth: Int) {
        switch block {
        case let heading as Heading:
            var style = style
            style.isBold = true
            style.scale = heading.level == 1 ? NotesStyle.heading1 : heading.level == 2 ? NotesStyle.heading2 : 1
            if heading.level >= 4 { style.color = secondary }
            paragraph(heading.children, style: style, spacingBefore: out.length > 0 ? size * 0.6 : 0)
        case let paragraph as Paragraph:
            self.paragraph(paragraph.children, style: style)
        case let quote as BlockQuote:
            var style = style
            style.color = secondary
            style.indent += 1
            blocks(Array(quote.children), style: style, depth: depth)
        case let list as UnorderedList:
            items(Array(list.listItems), ordered: nil, style: style, depth: depth)
        case let list as OrderedList:
            items(Array(list.listItems), ordered: Int(list.startIndex), style: style, depth: depth)
        case let code as CodeBlock:
            var style = style
            style.isCode = true
            let text = code.code.hasSuffix("\n") ? String(code.code.dropLast()) : code.code
            append(text.replacingOccurrences(of: "\n", with: "\u{2028}"), style: style)
            endParagraph(style: style)
        case let table as Markdown.Table:
            var head = style
            head.isBold = true
            row(Array(table.head.cells), style: head)
            for row in table.body.rows { self.row(Array(row.cells), style: style) }
        case is ThematicBreak:
            var style = style
            style.color = secondary
            append(String(repeating: "─", count: 12), style: style)
            endParagraph(style: style)
        case let html as HTMLBlock:
            append(html.rawHTML.trimmingCharacters(in: .newlines), style: style)
            endParagraph(style: style)
        default:
            blocks(Array(block.children), style: style, depth: depth)
        }
    }

    /// The items of a list, bulleted, numbered from `ordered`, or with their task boxes, each a
    /// level further in than `style`.
    mutating func items(_ items: [ListItem], ordered: Int?, style: Style, depth: Int) {
        var style = style
        style.indent += 1
        for (offset, item) in items.enumerated() {
            let marker =
                switch item.checkbox {
                case .checked: "☑"
                case .unchecked: "☐"
                case nil: ordered.map { "\($0 + offset)." } ?? (depth.isMultiple(of: 2) ? "•" : "◦")
                }
            let children = Array(item.children)
            for (index, child) in children.enumerated() {
                if index == 0, child is Paragraph {
                    var first = style
                    first.hangs = true
                    append(marker + "\t", style: first)
                    paragraph(child.children, style: first)
                } else if index == 0 {
                    var first = style
                    first.hangs = true
                    append(marker + "\t", style: first)
                    endParagraph(style: first)
                    block(child, style: style, depth: depth + 1)
                } else {
                    block(child, style: style, depth: depth + 1)
                }
            }
        }
    }

    /// A table's row, its cells apart by tabs.
    mutating func row(_ cells: [Markdown.Table.Cell], style: Style) {
        for (index, cell) in cells.enumerated() {
            if index > 0 { append("\t", style: style) }
            inlines(cell.children, style: style)
        }
        endParagraph(style: style)
    }

    /// `inlines` as a paragraph, and the end of it.
    mutating func paragraph(_ inlines: some Sequence<any Markup>, style: Style, spacingBefore: CGFloat = 0) {
        self.inlines(inlines, style: style)
        endParagraph(style: style, spacingBefore: spacingBefore)
    }

    /// Ends the paragraph being written, since the last line's end, giving it `style`'s indent.
    mutating func endParagraph(style: Style, spacingBefore: CGFloat = 0) {
        let paragraphStart = lastParagraphStart()
        out.append(NSAttributedString(string: "\n", attributes: attributes(for: style)))
        let range = NSRange(location: paragraphStart, length: out.length - paragraphStart)
        out.addAttribute(.paragraphStyle, value: paragraphStyle(for: style, spacingBefore: spacingBefore), range: range)
    }

    private func lastParagraphStart() -> Int {
        let text = out.string as NSString
        let found = text.range(of: "\n", options: .backwards)
        return found.location == NSNotFound ? 0 : found.location + 1
    }

    private func paragraphStyle(for style: Style, spacingBefore: CGFloat) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        let step = size * NotesStyle.indent
        let indent = CGFloat(style.indent) * step
        paragraph.headIndent = indent
        paragraph.firstLineHeadIndent = style.hangs ? indent - step : indent
        paragraph.tabStops =
            [NSTextTab(textAlignment: .left, location: indent)]
            + (1...6).map {
                NSTextTab(textAlignment: .left, location: indent + CGFloat($0) * size * 9)
            }
        paragraph.paragraphSpacing = size * 0.4
        paragraph.paragraphSpacingBefore = spacingBefore
        return paragraph
    }

    // MARK: Inlines

    mutating func inlines(_ inlines: some Sequence<any Markup>, style: Style) {
        for inline in inlines { self.inline(inline, style: style) }
    }

    mutating func inline(_ inline: any Markup, style: Style) {
        var style = style
        switch inline {
        case let text as Markdown.Text:
            append(text.string, style: style)
        case is SoftBreak, is LineBreak:
            append("\u{2028}", style: style)
        case let code as InlineCode:
            style.isCode = true
            append(code.code, style: style)
        case is Emphasis:
            style.isItalic = true
            inlines(inline.children, style: style)
        case is Strong:
            style.isBold = true
            inlines(inline.children, style: style)
        case is Strikethrough:
            style.isStruck = true
            style.color = secondary
            inlines(inline.children, style: style)
        case let link as Markdown.Link:
            style.link = link.destination.flatMap(URL.init(string:))
            inlines(link.children, style: style)
        case is Markdown.Image:
            break
        case let html as InlineHTML:
            append(html.rawHTML, style: style)
        default:
            inlines(inline.children, style: style)
        }
    }

    // MARK: Text

    func append(_ string: String, style: Style) {
        out.append(NSAttributedString(string: string, attributes: attributes(for: style)))
    }

    private func attributes(for style: Style) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.font: font(for: style), .foregroundColor: style.color]
        if style.isStruck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let link = style.link { attributes[.link] = link }
        return attributes
    }

    private func font(for style: Style) -> NotesFont {
        let size = size * style.scale
        let weight: NotesFont.Weight = style.isBold ? .semibold : .regular
        var font: NotesFont = style.isCode ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        if style.isItalic {
            #if os(macOS)
                font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
            #else
                font = font.fontDescriptor.withSymbolicTraits(.traitItalic).map { UIFont(descriptor: $0, size: size) } ?? font
            #endif
        }
        return font
    }
}
