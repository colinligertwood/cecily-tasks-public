import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The fonts and colours the table's rows use, in the system's text styles. On a selected row
/// in a list that has the keyboard, every colour is the selection's text colour.
@MainActor struct RowStyle {
    var isEmphasized = false

    /// A row's title.
    static let title = NSFont.text(.row)
    /// Everything in a row about its item: its tags, its age, the task it's under, the part of its
    /// notes search finds, and an event's details: the one size under the title.
    static let detail = NSFont.text(.detail)
    /// A row's details with monospaced digits, for its tags and its age, so dates, times and counts
    /// line up.
    static let figures = NSFont.figures()
    /// A row's tags' symbols, about as tall as their words' capitals.
    static let tagSymbolSize = (figures.pointSize * 0.8).rounded()
    /// A part's heading, and a day's name among a stop's events.
    static let label = NSFont.text(.label)

    /// A line of a row's title, and of its details: the heights rows are laid out in.
    static let titleLine = NSLayoutManager().defaultLineHeight(for: title)
    static let detailLine = NSLayoutManager().defaultLineHeight(for: detail)
    static let labelLine = NSLayoutManager().defaultLineHeight(for: label)
    /// The size of a row's marks, its circle, a note's page and an arrow: a circle as tall as a
    /// line of its title.
    static let markSize = (titleLine * 0.875).rounded()
    /// A chevron that folds and unfolds, on a row or a section: three-quarters of a circle.
    static let chevronSize = (markSize * 0.75).rounded()
    /// The width of the column of circles and dots at the start of each row; titles and
    /// headings start 8 points after it.
    static let markWidth = ceil(symbol("circle", size: markSize)?.size.width ?? 16)
    /// Where every row's and heading's text starts.
    static let textLeading = markWidth + Spacing.small

    /// Above and below a row's lines, and a nested row's, a little less so a task's subtasks sit
    /// closer to each other than to the rows around them.
    static let rowLeading = Spacing.row
    static let nestedRowLeading = Spacing.small
    /// Between a row's lines.
    static let detailsGap = Spacing.hairline
    /// An event's row: a line of title and a line of details, with a row's room above and below. An
    /// item's row is as tall as what it shows.
    static let rowHeight = ceil(rowLeading + titleLine + detailsGap + detailLine + rowLeading)
    /// Space above the list's first heading's text.
    static let headingPadding = Spacing.medium
    /// The narrowest a row's text is laid out, however little room the row has.
    static let leastTextWidth: CGFloat = 40

    var primary: NSColor { isEmphasized ? .alternateSelectedControlTextColor : .labelColor }
    var secondary: NSColor { isEmphasized ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.8) : .secondaryLabelColor }
    var tertiary: NSColor { isEmphasized ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.6) : .tertiaryLabelColor }

    /// The outline of the symbol `name`, when it's filled and there's an outline of it.
    static func outline(of name: String) -> String {
        let outline = name.split(separator: ".").filter { $0 != "fill" }.joined(separator: ".")
        return outline != name && NSImage(systemSymbolName: outline, accessibilityDescription: nil) != nil ? outline : name
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular, label: String? = nil) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }
}
