import CecilyKit
import SwiftUI
import TasksCore
import UIKit

/// A tag's symbol, in outline, and its words, small and grey so the title it's under leads, and
/// lighter when it's dimmed; a due date that has passed has its filled flag and words in the
/// problem colour, and one of today its filled flag in the text's colour.
struct TagView: View {
    let tag: RowTag

    /// Between a tag's symbol and its words: a space at the tags' size.
    static let symbolGap: CGFloat = 3

    var body: some View {
        let colour: AnyShapeStyle = tag.isOverdue ? AnyShapeStyle(.problem) : tag.isDimmed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary)
        HStack(spacing: Self.symbolGap) {
            Image(systemName: tag.isOverdue || tag.isDueToday ? tag.symbol : Self.outline(of: tag.symbol))
                .foregroundStyle(tag.isDueToday ? AnyShapeStyle(.primary) : colour)
            Text(tag.text)
        }
        .foregroundStyle(colour)
        .font(.subheadline.monospacedDigit())
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tag.spoken)
        .help(tag.help ?? "")
    }

    /// The outline of the symbol `name`, when it's filled and there's an outline of it.
    static func outline(of name: String) -> String {
        let outline = name.split(separator: ".").filter { $0 != "fill" }.joined(separator: ".")
        guard outline != name else { return name }
        return UIImage(systemName: outline) != nil ? outline : name
    }
}
