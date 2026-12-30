import CecilyKit
import SwiftUI
import TasksCore
import UIKit

/// What a row of the table shows, as attributed text.
enum PhoneRowText {
    /// A row's title.
    static var titleFont: UIFont { .preferredFont(forTextStyle: .body) }
    /// A row's details, the task above its title, and an event's times: the one size under the
    /// title, with monospaced digits so dates, times and counts line up.
    static var detailFont: UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
    }
    /// A line of a row's title, and of its details: the heights rows are laid out in.
    static var titleLine: CGFloat { ceil(titleFont.lineHeight) }
    static var detailLine: CGFloat { ceil(detailFont.lineHeight) }
    /// A group's heading.
    static var headingFont: UIFont { .preferredFont(forTextStyle: .headline) }
    /// A line under a group's heading.
    static var subheadingFont: UIFont { .preferredFont(forTextStyle: .headline) }
    /// A day's name over its events, and under Calendar's heading: the details' size, semibold.
    static var dayFont: UIFont {
        UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
    }

    /// A heading's line in its font.
    static func font(of line: PhoneListPart.Line) -> UIFont {
        line.isDay ? dayFont : line.isSub ? subheadingFont : headingFont
    }

    /// `symbol`, if there is one and it isn't empty, before `text`, `gap` apart.
    static func line(
        _ symbol: String?, _ text: String, font: UIFont, color: UIColor, symbolColor: UIColor? = nil, gap width: CGFloat = TagView.symbolGap
    ) -> NSAttributedString {
        let line = NSMutableAttributedString()
        if let symbol, !symbol.isEmpty, let image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font)) {
            let attachment = NSTextAttachment(image: image.withTintColor(symbolColor ?? color, renderingMode: .alwaysOriginal))
            line.append(NSAttributedString(attachment: attachment))
            line.append(gap(width, in: font))
        }
        line.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        return line
    }

    /// The outline of the symbol `name`, when it's filled and there's an outline of it.
    static func outline(of name: String) -> String {
        TagView.outline(of: name)
    }

    /// The task `row`'s item is under, for the line above its title, when it's a subtask shown
    /// without its task; nil for any other row.
    static func task(of row: ListRow) -> NSAttributedString? {
        guard row.under == nil, let task = row.item.project else { return nil }
        return line(nil, task.displayTitle, font: detailFont, color: .secondaryLabel)
    }

    /// A space `width` wide in `font`. Kerning an attachment doesn't move what follows it, so a
    /// space after a symbol is kerned to the width instead.
    private static func gap(_ width: CGFloat, in font: UIFont) -> NSAttributedString {
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        return NSAttributedString(string: " ", attributes: [.font: font, .kern: width - space])
    }

    /// A row's title colour, as the Mac's rows have it: grey when it's untitled, done, raised or
    /// waiting its turn, lighter while it's hidden, and otherwise the text's.
    static func titleColor(of item: Item, isDimmed: Bool, isRaised: Bool = false, today: LocalDate) -> UIColor {
        if item.title.isEmpty || item.isDone || isRaised || isDimmed { return .secondaryLabel }
        return item.isHidden(today: today) ? .tertiaryLabel : .label
    }

    static func title(of row: ListRow, today: LocalDate) -> NSAttributedString {
        let item = row.item
        let color = titleColor(of: item, isDimmed: row.isDimmed, today: today)
        var attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: color]
        if item.isDone { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return NSAttributedString(string: item.displayTitle, attributes: attributes)
    }

    /// `tags` on one line, or nil when there are none: each its symbol in outline and its words, in
    /// grey, or red for a due date that has passed, a space's width apart, and `Spacing.tagGap`
    /// from one tag's words to the next's symbol. A due date of today or earlier keeps its filled
    /// flag, today's in the text's colour.
    static func details(_ tags: [RowTag]) -> NSAttributedString? {
        guard !tags.isEmpty else { return nil }
        let line = NSMutableAttributedString()
        for (index, tag) in tags.enumerated() {
            if index > 0 { line.addAttribute(.kern, value: Spacing.tagGap, range: NSRange(location: line.length - 1, length: 1)) }
            // A due date that has passed is the one thing on a row in the problem colour.
            let grey: UIColor = tag.isOverdue ? UIColor(Color.problem) : tag.isDimmed ? .tertiaryLabel : .secondaryLabel
            let symbol = tag.isOverdue || tag.isDueToday ? tag.symbol : outline(of: tag.symbol)
            line.append(
                Self.line(symbol, tag.text, font: detailFont, color: grey, symbolColor: tag.isDueToday ? .label : nil, gap: Spacing.tagWordGap))
        }
        return line
    }

    /// An event's row, laid out as an item's: its calendar's dot beside its title, and under it, as
    /// words with no symbols, when it starts and ends, with its day when `showsDay`, and the name of its room, lighter
    /// when `isPast`, as one that's over is on Today, which `open` opens.
    static func entry(_ event: CalendarEvent, showsDay: Bool, isPast: Bool = false, open: @escaping (CalendarEvent) -> Void) -> PhoneTableEntry {
        let calendar = CalendarFeed.shared.color(of: event.calendarID).map { UIColor($0) }
        let colour = calendar.flatMap { $0.cgColor.components } ?? []
        var tags = [RowTag(event.when(showsDay: showsDay), symbol: "")]
        if let room = CalendarFeed.shared.room(of: event) { tags.append(RowTag(room, symbol: "")) }
        for index in tags.indices { tags[index].isDimmed = isPast }
        return .other(
            id: event.id, title: title(of: event, isPast: isPast), details: details(tags),
            mark: .dot(isPast ? .tertiaryLabel : calendar ?? .secondaryLabel),
            look: "\(event.isCancelled)/\(isPast)/" + colour.map { String(format: "%.3f", $0) }.joined(separator: ","), tap: { open(event) })
    }

    /// A day's name over its events, "Wednesday 18 November", in the text's colour.
    static func day(_ day: LocalDate) -> NSAttributedString {
        line(nil, dayName(day), font: dayFont, color: .label)
    }

    static func dayName(_ day: LocalDate) -> String {
        day.date(in: .current, hour: 12).formatted(Date.FormatStyle().weekday(.wide).day().month(.wide))
    }

    static func title(of event: CalendarEvent, isPast: Bool = false) -> NSAttributedString {
        let colour: UIColor = event.isCancelled || isPast ? .secondaryLabel : .label
        var attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: colour]
        if event.isCancelled { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return NSAttributedString(string: event.title.isEmpty ? "Untitled" : event.title, attributes: attributes)
    }
}

/// What's at the start of a row, in a column of its own: a grey circle that marks the item done, as
/// tall as a line of the title at every depth; an arrow for an item with subtasks, which shows or
/// folds them; a page for a note, which is kept rather than done; or an event's dot, in its
/// calendar's colour. Every mark is regular weight.
enum PhoneRowMark {
    case circle(isDone: Bool)
    case arrow(isOpen: Bool)
    case note
    case dot(UIColor)

    /// The circle's size.
    static var size: CGFloat { (PhoneRowText.titleLine * 0.875).rounded() }

    /// How wide the column is, and so how far in every row's text starts.
    static var column: CGFloat {
        ceil(symbol("circle", size: size)?.size.width ?? 20)
    }

    /// Between the column and the row's text.
    static let gap: CGFloat = 12

    var image: UIImage? {
        switch self {
        case .circle(let isDone):
            return Self.symbol(isDone ? "checkmark.circle" : "circle", size: Self.size)?
                .withTintColor(isDone ? .secondaryLabel : .tertiaryLabel, renderingMode: .alwaysOriginal)
        case .arrow(let isOpen):
            return Self.symbol(isOpen ? "chevron.down" : "chevron.right", size: (Self.size * 0.75).rounded())?
                .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
        case .note:
            return Self.symbol("doc.text", size: Self.size * 0.8)?
                .withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)
        case .dot(let color):
            return Self.symbol("circle.fill", size: UIFont.preferredFont(forTextStyle: .caption2).pointSize)?
                .withTintColor(color, renderingMode: .alwaysOriginal)
        }
    }

    private static func symbol(_ name: String, size: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
    }
}

/// A row's mark, which takes taps a little beyond its edges.
private final class MarkButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -12, dy: -12).contains(point)
    }
}

/// A row: its mark, and beside it its title and a line of details under it, after a line of the
/// task it's under when it shows one, laid out from its top, a row's room above its lines and 2
/// points between them, for the fixed height of its form (`PhoneRowHeight.item`). Every row's text starts after the marks' column,
/// whether or not it has a mark, and no line divides one row from the next.
final class PhoneRowCell: UITableViewCell {
    static let identifier = "row"

    private let mark = MarkButton(type: .custom)
    private var markCentre: NSLayoutConstraint?
    /// The mark in the middle of the title's first line.
    private var markOnTitle: NSLayoutConstraint?
    private var onMark: (() -> Void)?
    private let title = UILabel()
    private let details = UILabel()
    private let task = UILabel()
    private var leading: NSLayoutConstraint?
    private var linesTop: NSLayoutConstraint?
    private let lines = UIStackView()

    override init(style: CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        insetsLayoutMarginsFromSafeArea = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        for label in [task, title, details] {
            label.numberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            lines.addArrangedSubview(label)
        }
        task.isHidden = true
        lines.axis = .vertical
        lines.alignment = .leading
        lines.spacing = Spacing.tagLine
        lines.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(lines)
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.addAction(UIAction { [weak self] _ in self?.onMark?() }, for: .primaryActionTriggered)
        contentView.addSubview(mark)
        let markCentre = mark.centerXAnchor.constraint(equalTo: contentView.leadingAnchor)
        self.markCentre = markCentre
        let markOnTitle = mark.centerYAnchor.constraint(equalTo: title.firstBaselineAnchor)
        self.markOnTitle = markOnTitle
        let leading = lines.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Spacing.rowSide)
        self.leading = leading
        let linesTop = lines.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Spacing.rowRoom)
        self.linesTop = linesTop
        NSLayoutConstraint.activate([
            markCentre, markOnTitle,
            leading, linesTop,
            lines.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Spacing.rowSide),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from a storyboard")
    }

    /// Shows the row, with `mark` at its start, which `onMark`, when there is one, is run by a tap
    /// on, `task` above its title, and its lines `room` down from its top.
    func show(
        title: NSAttributedString, details: NSAttributedString?, task: NSAttributedString? = nil, room: CGFloat = Spacing.rowRoom,
        depth: Int = 0, mark: PhoneRowMark? = nil, onMark: (() -> Void)? = nil
    ) {
        backgroundColor = .clear
        lines.isHidden = false
        selectionStyle = .default
        linesTop?.constant = room
        self.task.attributedText = task
        self.task.isHidden = task == nil
        self.title.attributedText = title
        self.details.attributedText = details
        self.details.isHidden = details == nil
        let column = PhoneRowMark.column
        let start = Spacing.rowSide + CGFloat(depth) * Spacing.rowStep
        leading?.constant = start + column + PhoneRowMark.gap
        markCentre?.constant = start + column / 2
        let font = PhoneRowText.titleFont
        markOnTitle?.constant = font.lineHeight / 2 - font.ascender
        self.mark.setImage(mark?.image, for: .normal)
        self.mark.isHidden = mark == nil
        self.mark.isUserInteractionEnabled = onMark != nil
        self.onMark = onMark
        if case .circle(let isDone) = mark {
            self.mark.accessibilityLabel = isDone ? "Mark as Not Done" : "Done"
            self.mark.isAccessibilityElement = onMark != nil
        } else if case .arrow(let isOpen) = mark {
            self.mark.accessibilityLabel = isOpen ? "Hide Subtasks" : "Show Subtasks"
            self.mark.isAccessibilityElement = onMark != nil
        } else {
            self.mark.isAccessibilityElement = false
        }
    }
}

/// A heading's button at its end: its title, and what it does.
struct PhoneHeaderAction {
    let title: String
    let run: () -> Void
}

/// A heading over a part of the table, on a band of its own, starting where its rows' text does: a
/// line for each thing the part's rows have in common, each cut short when it's too long for one,
/// and its action, when it has one, as a quiet button at its end, level with its first line.
final class PhoneHeaderView: UITableViewHeaderFooterView {
    static let identifier = "heading"

    private let label = UILabel()
    private let button = UIButton(configuration: .plain())
    private var beforeButton: NSLayoutConstraint?
    private var leading: NSLayoutConstraint?
    private var shown: (lines: [PhoneListPart.Line], action: String?)?
    private var run: (() -> Void)?

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        insetsLayoutMarginsFromSafeArea = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        let leading = label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
        leading.isActive = true
        self.leading = leading
        let trailing = label.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Spacing.rowSide)
        trailing.priority = .defaultHigh
        trailing.isActive = true
        label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: PhoneRowHeight.headerPadding).isActive = true
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isHidden = true
        button.addAction(UIAction { [weak self] _ in self?.run?() }, for: .primaryActionTriggered)
        contentView.addSubview(button)
        button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Spacing.rowSide).isActive = true
        button.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor).isActive = true
        beforeButton = label.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -Spacing.tagGap)
        var band = UIBackgroundConfiguration.clear()
        band.visualEffect = UIBlurEffect(style: .systemThinMaterial)
        backgroundConfiguration = band
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from a storyboard")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        shown = nil
    }

    func show(_ lines: [PhoneListPart.Line], action: PhoneHeaderAction? = nil) {
        run = action?.run
        guard shown.map({ $0.lines != lines || $0.action != action?.title }) ?? true else { return }
        shown = (lines, action?.title)
        if let action {
            var button = UIButton.Configuration.plain()
            button.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0)
            button.attributedTitle = AttributedString(
                action.title, attributes: AttributeContainer([.font: PhoneRowText.detailFont, .foregroundColor: UIColor.secondaryLabel]))
            self.button.configuration = button
        }
        button.isHidden = action == nil
        beforeButton?.isActive = action != nil
        leading?.constant = Spacing.rowSide + PhoneRowMark.column + PhoneRowMark.gap
        let text = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            let font = PhoneRowText.font(of: line)
            if index > 0 { text.append(NSAttributedString(string: "\n", attributes: [.font: font])) }
            text.append(PhoneRowText.line(nil, line.name, font: font, color: line.isSub && !line.isDay ? .secondaryLabel : .label))
        }
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: truncating, range: NSRange(location: 0, length: text.length))
        label.numberOfLines = max(lines.count, 1)
        label.attributedText = text
    }
}
