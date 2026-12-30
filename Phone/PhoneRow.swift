import CecilyKit
import SwiftUI
import TasksCore

/// An item's row, as the lists' table draws one: its title on one line, struck through once it's
/// done and coloured as the table's are (`PhoneRowText.titleColor`), and under it a line of the
/// details worth a glance, leaving out those it shares with `under`, the task it's shown under. A
/// tag that doesn't fit is shortened. `isRaised` is for a row of a meeting's To Raise list, and
/// `isDimmed` for a step waiting its turn.
struct PhoneRow: View {
    let item: Item
    var under: Item?
    var isRaised = false
    var isDimmed = false
    @Environment(TasksDay.self) private var day

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.rowLines) {
            Text(item.displayTitle)
                .font(.role(.row))
                .lineLimit(1)
                .strikethrough(item.isDone)
                .foregroundStyle(
                    Color(uiColor: PhoneRowText.titleColor(of: item, isDimmed: isDimmed, isRaised: isRaised, today: day.today)))
            let tags = PhoneTags.glance(item, under: under, today: day.today)
            if !tags.isEmpty {
                HStack(spacing: Spacing.tagGap) {
                    ForEach(tags) { TagView(tag: $0) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

}

/// An item's details as the tags its row shows.
enum PhoneTags {
    /// The most a row shows: the first two of the earlier of its due and scheduled dates, due when they're the same day or it's overdue, who's waiting for it, and what's set
    /// apart; leaving out, as the Mac's rows do, the details it shares with `under`, the row it's
    /// nested under.
    static func glance(_ item: Item, under: Item? = nil, today: LocalDate) -> [RowTag] {
        let row = RowValue(
            ItemDetails(showing: item, today: today), above: under.map { ItemDetails(showing: $0, today: today) }, showsHidden: false,
            narrowedToArea: false)
        var date = ItemField.due
        if !item.isOverdue(.due, today: today), let scheduled = item.day(.scheduled), item.day(.due).map({ scheduled < $0 }) ?? true {
            date = .scheduled
        }
        let details = [date, .promisedTo].flatMap { field in
            row.details.first { $0.field == field }?.tags ?? []
        }
        return Array((details + row.apart).prefix(2))
    }
}

/// The iPhone app's own sizes, beside CecilyKit's spacing scale.
extension Spacing {
    /// Between a row's title and its tags, and between lines of tags.
    static let tagLine: CGFloat = 2
    /// Between two tags, from one's words to the next one's symbol.
    static let tagGap: CGFloat = 8
    /// Between a tag's symbol and its words in a list's row: a space at the details' size.
    static let tagWordGap: CGFloat = 3
    /// Above and below a list row's lines, and a nested row's.
    static let rowRoom: CGFloat = 12
    static let nestedRowRoom: CGFloat = 10
    /// Between a list row's title and its details.
    static let rowLines: CGFloat = 4
    /// From the screen's edge to a list row's text.
    static let rowSide: CGFloat = 20
    /// How far a subtask's row steps in under its task's.
    static let rowStep: CGFloat = 16
}
