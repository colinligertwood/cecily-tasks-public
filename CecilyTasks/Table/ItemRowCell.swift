import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The forms an item's row takes in a list, by what it shows: its title alone, with a line of its
/// details under it, with the task it's under on a line above it, or both. Each form's lines are
/// fixed, worked out once from the fonts' line heights, so a row is laid out, and its height known,
/// without measuring it: a line's text on its baseline, 2 points between lines, and the row's room
/// above and below, less for a nested row.
enum RowForm: CaseIterable {
    case title
    case titleDetails
    case taskTitle
    case taskTitleDetails

    init(hasTask: Bool, hasDetails: Bool) {
        self = hasTask ? (hasDetails ? .taskTitleDetails : .taskTitle) : (hasDetails ? .titleDetails : .title)
    }

    var hasTask: Bool { self == .taskTitle || self == .taskTitleDetails }
    var hasDetails: Bool { self == .titleDetails || self == .taskTitleDetails }

    /// Where a form's lines start, down from the row's top, and the row's height.
    struct Layout {
        let task: CGFloat?
        let title: CGFloat
        let details: CGFloat?
        let height: CGFloat
    }

    /// The form's lines in a row, or in a nested one.
    func layout(nested: Bool) -> Layout {
        (nested ? Self.nested : Self.top)[self] ?? Self.lines(of: self, room: RowStyle.rowLeading)
    }

    private static let top = Dictionary(uniqueKeysWithValues: allCases.map { ($0, lines(of: $0, room: RowStyle.rowLeading)) })
    private static let nested = Dictionary(uniqueKeysWithValues: allCases.map { ($0, lines(of: $0, room: RowStyle.nestedRowLeading)) })

    private static func lines(of form: RowForm, room: CGFloat) -> Layout {
        var y = room
        var task: CGFloat?
        if form.hasTask {
            task = y
            y += RowStyle.detailLine + RowStyle.detailsGap
        }
        let title = y
        y += RowStyle.titleLine
        var details: CGFloat?
        if form.hasDetails {
            y += RowStyle.detailsGap
            details = y
            y += RowStyle.detailLine
        }
        return Layout(task: task, title: title, details: details, height: ceil(y + room))
    }
}

/// An item's row: its circle, which marks it done, or for a note a page, which
/// does nothing, or for an item with subtasks the list shows an arrow, which shows or folds them,
/// its title, its details as tags that open their editors, and the start of its notes. In
/// a meeting's To Raise list, a speech bubble at its end, filled with a tick once it's been raised
/// there, marks it raised at that meeting, unless it's done, and its title is then grey, as a done
/// one's is, without being struck through. While rows just put under it are held there, an Undo
/// button at its end puts them back. A row is as tall as what it shows: its title wraps when the
/// list wraps titles, and its tags are on one line, those of `budget` when it has one, with
/// `RowStyle.rowLeading` above and below. A subtask nested under its task is indented a step, with
/// `RowStyle.nestedRowLeading` above and below; one shown without its task has the
/// task's name above its title, small and grey, in place of its Under tag. A hidden or dimmed
/// row is drawn lighter.
final class ItemRowCell: TableRowCell {
    static let identifier = NSUserInterfaceItemIdentifier("ItemRowCell")
    var content: ItemRowContent?
    weak var model: AppModel?
    /// Which of its item's details it shows; nil for every one.
    var budget: RowBudget?
    /// Whether the title wraps onto as many lines as it needs, the row growing to fit.
    var wrapsTitle = false {
        didSet {
            guard wrapsTitle != oldValue else { return }
            fitTitle()
            drawn = nil
        }
    }
    /// Whether it's a tile: as tall as what it shows and at least `leastTileHeight`, laid out in
    /// lines from its top, as a row is, with its circle on its title's first line: its task on a
    /// line above its title, its title on up to `tileTitleLines` lines, cut short after, and its
    /// details under it, a detail to a line, cut short to fit it. Its tags only show what's set, so the tile is dragged from anywhere but
    /// its circle.
    var isTile = false {
        didSet {
            guard isTile != oldValue else { return }
            fitTitle()
            drawn = nil
        }
    }
    /// The room inside a tile around what it shows.
    private static let tileMargin = Spacing.medium
    static let tileTitleLines = 2

    /// A tile's row's height, from its lines: its task's line when it shows one, its title's
    /// lines and its rows of details, each its font's line height with 2 points between, the room
    /// inside the tile and around it, and at least `leastTileHeight`.
    private static func tileHeight(task: Bool, titleLines: Int, detailRows: Int) -> CGFloat {
        max(fittingHeight(task: task, titleLines: titleLines, detailRows: detailRows), leastTileHeight)
    }

    /// The room on a tile between its title and its details, a little more than between its lines
    /// of details, so they read as what's said about it.
    static let tileTitleGap = Spacing.tight

    private static func fittingHeight(task: Bool, titleLines: Int, detailRows: Int) -> CGFloat {
        var lines = CGFloat(titleLines) * RowStyle.titleLine
        if task { lines += RowStyle.detailLine + RowStyle.detailsGap }
        if detailRows > 0 {
            lines += tileTitleGap + CGFloat(detailRows) * RowStyle.detailLine + CGFloat(detailRows - 1) * RowStyle.detailsGap
        }
        return ceil(lines + 2 * tileMargin) + 1 + 2 * ItemRowView.tileInset.height
    }

    /// The least height of a tile's row: room for two lines of title.
    static let leastTileHeight = fittingHeight(task: false, titleLines: tileTitleLines, detailRows: 0)

    /// How many lines a tile's title takes at `width`, as `title` measures it: one or two.
    private static func titleLines(of title: RowLabel, at width: CGFloat) -> Int {
        title.height(at: width) > title.height(at: .greatestFiniteMagnitude) + 1 ? tileTitleLines : 1
    }

    /// How many lines of details a tile has for `row`: one for each detail and each of its contexts,
    /// then its subtasks' count, each tag set apart, and its marks.
    static func tileCells(_ row: RowValue) -> Int {
        let details = row.details.reduce(0) { $0 + ($1.field == .contexts ? $1.tags.count : 1) }
        return details + (row.subtasks == nil ? 0 : 1) + row.apart.count + (row.marks.isEmpty ? 0 : 1)
    }

    /// A title, an age and an Undo button, as a tile has them, for working out tiles' heights.
    private static let sizer: (title: RowLabel, age: RowLabel, undo: NSButton) = {
        let title = RowLabel(wraps: true)
        title.maximumNumberOfLines = tileTitleLines
        let undo = NSButton(title: "Undo", target: nil, action: nil)
        styleUndo(undo)
        return (title, RowLabel(wraps: false), undo)
    }()

    /// The height of `row`'s tile at `width`, as laying it out gives it, worked out without a
    /// tile: its title at the width its age and any Undo leave it, its task's line, and its
    /// lines of details.
    static func tileHeight(_ row: RowValue, showsUndo: Bool, width: CGFloat) -> CGFloat {
        var trailing = width
        if showsUndo { trailing -= sizer.undo.fittingSize.width + 8 }
        if let age = row.age {
            sizer.age.show(age, font: RowStyle.figures, color: .labelColor)
            trailing -= sizer.age.naturalWidth + 8
        }
        trailing -= RowStyle.textLeading
        sizer.title.show(row.title, font: RowStyle.title, color: .labelColor)
        return tileHeight(
            task: row.task != nil, titleLines: titleLines(of: sizer.title, at: max(trailing, RowStyle.leastTextWidth)), detailRows: tileCells(row))
    }

    private static func styleUndo(_ undo: NSButton) {
        undo.bezelStyle = .push
        undo.controlSize = .small
        undo.font = .text(.detail)
    }

    /// Wraps the title as a tile's, or onto as many lines as it needs, or not at all.
    private func fitTitle() {
        title.wraps = isTile || wrapsTitle
        if isTile { title.maximumNumberOfLines = Self.tileTitleLines }
    }

    private let container = RowView()
    private let bullet = NSButton()
    private let raisedMark = NSButton()
    private let title = RowLabel(wraps: false)
    /// The task the item is under: under a tile's title, and above a row's when the row isn't
    /// nested under it.
    private let task = RowLabel(wraps: false)
    /// Whether the row has the task it's under above its title.
    /// Its form, when it's a row rather than a tile.
    private var form = RowForm.title
    private var groups: [[NSView]] = []
    /// What the flag after its title says, when its due date is today or has passed.
    private var overdue: String?
    /// The flag at the end of the title's line of a row whose due date is today, in the text's
    /// colour, or has passed, in red, the date in its help tag.
    private let flag = NSImageView()
    private static let flagImage = RowStyle.symbol("flag.fill", size: RowStyle.tagSymbolSize, label: "Overdue")
    private static let flagWidth = flagImage?.size.width ?? 0
    /// The tags after its title, on the title's line: who it's for.
    private var afterTitle: [NSView] = []
    private let excerpt = RowLabel(wraps: false)
    private let age = RowLabel(wraps: false)
    private let undo = NSButton(title: "Undo", target: nil, action: nil)
    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        addSubview(container)
        bullet.isBordered = false
        bullet.imagePosition = .imageOnly
        bullet.setButtonType(.momentaryChange)
        bullet.target = self
        bullet.action = #selector(toggleDone)
        raisedMark.isBordered = false
        raisedMark.imagePosition = .imageOnly
        raisedMark.setButtonType(.momentaryChange)
        raisedMark.target = self
        raisedMark.action = #selector(toggleRaised)
        Self.styleUndo(undo)
        undo.target = self
        undo.action = #selector(undoMove)
        flag.image = Self.flagImage
        flag.isHidden = true
        for view in [bullet, raisedMark, title, task, excerpt, age, undo, flag] as [NSView] { container.addSubview(view) }
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// What `content`'s row shows, worked out from its item.
    static func value(of content: ItemRowContent, model: AppModel) -> RowValue {
        RowValue(
            ItemDetails(showing: content.item, today: model.today),
            above: content.nestedUnder.map { ItemDetails(showing: $0, today: model.today) }, isSubItem: content.isSubItem,
            depth: content.depth, isDimmed: content.isDimmed, age: content.age, excerpt: content.excerpt, showsHidden: model.showsHidden,
            narrowedToArea: model.area != nil)
    }

    /// The form of `content`'s row showing `row`: the task's line above its title when it's a
    /// subtask shown without its task, and a line of details when it has any.
    static func form(of content: ItemRowContent, showing row: RowValue) -> RowForm {
        let hasTask = content.depth == 0 && content.item.project != nil && row.details.contains { $0.field == .project }
        let hasTags =
            row.details.contains { !(hasTask && $0.field == .project) } || !row.marks.isEmpty || !row.apart.isEmpty
        return RowForm(hasTask: hasTask, hasDetails: hasTags || !row.excerpt.isEmpty)
    }

    /// Shows `content` as `value`, or else as it works it out from the item, and returns whether
    /// that drew the row again.
    @discardableResult func show(_ content: ItemRowContent, value: RowValue? = nil, model: AppModel) -> Bool {
        self.content = content
        given = value
        self.model = model
        return render()
    }

    /// What the row shows, when the list gave it.
    private var given: RowValue?

    @objc private func toggleSubtasks() {
        guard let content, let model else { return }
        model.toggleSubtasks(of: content.item)
    }

    @objc private func toggleDone() {
        guard let content, let model else { return }
        model.toggleDone([content.item])
    }

    @objc private func toggleRaised() {
        content?.raise?()
    }

    @objc private func undoMove() {
        model?.undoMoveUnderTask()
    }

    /// What it last drew: its row, whether its Undo button showed, whether it could be ticked as
    /// raised, and whether it was selected.
    private struct Drawn: Equatable {
        let row: RowValue
        let showsUndo: Bool
        let raises: Bool
        let isOpen: Bool
        let opens: Bool
        let isEmphasized: Bool
    }
    private var drawn: Drawn?

    override func build() -> Bool {
        guard let content, let model else { return false }
        let item = content.item
        let style = style
        let value = given ?? Self.value(of: content, model: model)
        let row = isTile ? value : value.onRow(budget)
        let now = Drawn(
            row: row, showsUndo: model.hold?.task == item.id, raises: content.raise != nil, isOpen: model.showsSubtasks(of: item),
            opens: row.subtasks != nil && content.hasSubtasks != false, isEmphasized: style.isEmphasized)
        guard now != drawn else { return false }
        drawn = now
        let isDone = row.isDone
        container.alphaValue = row.isHidden ? 0.5 : 1

        if now.opens, !isTile {
            // A task with subtasks the list shows has an arrow in the circle's place, which shows or
            // folds them.
            let label = now.isOpen ? "Hide Subtasks" : "Show Subtasks"
            bullet.image = RowStyle.symbol(
                now.isOpen ? "chevron.down" : "chevron.right", size: RowStyle.chevronSize, label: label)
            bullet.contentTintColor = style.secondary
            bullet.setAccessibilityLabel(label)
            bullet.action = #selector(toggleSubtasks)
            bullet.setAccessibilityElement(true)
        } else if row.takesDone {
            let label = ItemAction.doneName(isDone: isDone)
            let size = RowStyle.markSize
            bullet.image = RowStyle.symbol(isDone ? "checkmark.circle" : "circle", size: size, label: label)
            bullet.contentTintColor = isDone ? style.secondary : style.tertiary
            bullet.setAccessibilityLabel(label)
            bullet.action = #selector(toggleDone)
            bullet.setAccessibilityElement(true)
        } else {
            // A note is kept, not done: a page in the circle's place, which does nothing.
            bullet.image = RowStyle.symbol("doc.text", size: RowStyle.markSize * 0.8)
            bullet.contentTintColor = style.tertiary
            bullet.action = nil
            bullet.setAccessibilityElement(false)
        }

        raisedMark.isHidden = content.raise == nil || row.raised == nil || isDone
        if !raisedMark.isHidden {
            let isRaised = row.raised == true
            let label = Raisings.markName(isRaised: isRaised)
            raisedMark.image = RowStyle.symbol(
                isRaised ? "checkmark.bubble.fill" : "text.bubble",
                size: RowStyle.markSize, label: label)
            raisedMark.contentTintColor = isRaised ? style.secondary : style.tertiary
            raisedMark.toolTip = isRaised ? "Raised at this meeting" : "Mark as raised at this meeting"
            raisedMark.setAccessibilityLabel(label)
        }

        let titleColor = row.isUntitled || isDone || row.raised == true || row.isDimmed ? style.secondary : style.primary
        title.show(row.title, font: RowStyle.title, color: titleColor, struck: isDone)
        form = Self.form(of: content, showing: row)
        let ownTask = !isTile && form.hasTask ? item.project?.displayTitle : nil
        toolTip = isTile ? row.title : nil
        let taskName = isTile ? row.task : ownTask
        task.isHidden = taskName == nil
        task.show(taskName ?? "", font: isTile ? RowStyle.detail : RowStyle.figures, color: style.secondary)

        for view in groups.flatMap(\.self) + afterTitle { view.removeFromSuperview() }
        (groups, afterTitle) = tagGroups(row, item: item, model: model, style: style, leavesOutTask: ownTask != nil)
        for view in groups.flatMap(\.self) + afterTitle { container.addSubview(view) }
        let passed = row.beforeTitle.flatMap(\.tags)
        let isOverdue = passed.contains(where: \.isOverdue)
        overdue =
            passed.isEmpty ? nil : passed.map { [$0.help, $0.text.lowercased()].compactMap(\.self).joined(separator: ", ") }.joined(separator: "; ")
        flag.isHidden = overdue == nil || isTile
        flag.toolTip = overdue
        flag.setAccessibilityLabel(overdue)
        flag.contentTintColor = style.isEmphasized ? .alternateSelectedControlTextColor : isOverdue ? NSColor(Color.problem) : style.primary

        excerpt.isHidden = row.excerpt.isEmpty
        excerpt.show(row.excerpt, font: RowStyle.detail, color: style.secondary)

        age.isHidden = row.age == nil
        age.show(row.age ?? "", font: RowStyle.figures, color: style.secondary)

        undo.isHidden = !now.showsUndo
        let label = ownTask.map { "\(row.title), in \($0)" } ?? row.title
        setAccessibilityLabel(overdue == nil ? label : isOverdue ? "\(label), overdue" : "\(label), due today")
        return true
    }

    /// The row's tags in their groups, each group kept together: its subtasks' count, the details,
    /// then the marks, then, set apart, "No Next Action" and where a trashed item came from; and
    /// the tags after its title. A tile's are its lines instead: a line for each detail and each of
    /// its contexts, then its subtasks' count, each tag set apart, and its marks.
    private func tagGroups(
        _ row: RowValue, item: Item, model: AppModel, style: RowStyle, leavesOutTask: Bool = false
    ) -> (groups: [[NSView]], after: [NSView]) {
        let isTile = isTile
        let buttons = { [weak self, weak model] (detail: RowValue.Detail) -> [NSView] in
            let field = detail.field
            // A tile's contexts are a tag each.
            let parts = isTile && field == .contexts ? detail.tags.map { [$0] } : [detail.tags]
            return parts.map { tags in
                let tag = tags.first
                // A due date that has passed is the one thing on a row in the problem colour; one of
                // today has its flag in the text's colour.
                let isOverdue = tags.contains(where: \.isOverdue) && !style.isEmphasized
                let isDueToday = tags.contains(where: \.isDueToday)
                let words = tag?.isDimmed == true ? style.tertiary : style.secondary
                let text = tags.map(\.text).joined(separator: ", ")
                let opens: ((TagButton) -> Void)? =
                    isTile
                    ? nil
                    : { [weak self, weak model] tag in
                        guard let model else { return }
                        self?.table?.edit(field, of: item, at: tag, model: model)
                    }
                let button = TagButton(
                    symbol: tag?.symbol ?? field.symbol, text: text.isEmpty ? nil : text, color: words,
                    symbolColor: style.isEmphasized ? words : isOverdue ? NSColor(Color.problem) : isDueToday ? style.primary : nil,
                    keepsFill: tags.contains { $0.isOverdue || $0.isDueToday }, help: tag?.help, action: opens)
                button.field = field
                button.setAccessibilityLabel(field.placeholder)
                button.setAccessibilityValue(tags.map { ($0.help ?? $0.text) + ($0.isOverdue ? ", overdue" : "") }.joined(separator: ", "))
                if opens != nil { button.setAccessibilityHelp("Edits it") }
                return button
            }
        }
        // A tag that only shows something has its symbol in its words' colour on a selected row.
        let shownSymbol = style.isEmphasized ? style.secondary : nil
        // A tile counts its subtasks done; a row's arrow says it has them.
        let subtasks: [NSView]? =
            !isTile
            ? nil
            : row.subtasks.map { subtasks in
                let view = TagButton(
                    symbol: subtasks.symbol, text: subtasks.text, color: style.secondary, symbolColor: shownSymbol, help: subtasks.spoken, action: nil
                )
                view.setAccessibilityLabel(subtasks.spoken)
                return [view]
            }
        let marks: [NSView] = row.marks.map { mark in
            let view = TagButton(
                symbol: mark.symbol, text: isTile ? mark.text : nil, color: style.secondary, symbolColor: shownSymbol,
                help: isTile ? mark.help : mark.text, action: nil)
            view.setAccessibilityLabel(mark.spoken)
            return view
        }
        let apart: [NSView] = row.apart.map { tag in
            let view = TagButton(symbol: tag.symbol, text: tag.text, color: style.secondary, symbolColor: shownSymbol, help: tag.help, action: nil)
            view.setAccessibilityLabel(tag.spoken)
            return view
        }
        if isTile {
            let cells = row.details.flatMap { detail in detail.field == .contexts ? buttons(detail).map { [$0] } : [buttons(detail)] }
            return (cells + [subtasks].compactMap(\.self) + apart.map { [$0] } + (marks.isEmpty ? [] : [marks]), [])
        }
        // Each detail goes in the row's order, and one that doesn't fit is left out by itself.
        var groups: [[NSView]] = row.details.filter { !(leavesOutTask && $0.field == .project) }.flatMap(buttons).map { [$0] }
        if let subtasks { groups.insert(subtasks, at: 0) }
        if !marks.isEmpty { groups.append(marks) }
        if !apart.isEmpty { groups.append(apart) }
        return (groups, row.afterTitle.flatMap(buttons))
    }

    /// Where the editor of `request` points, in the cell: the symbol of the detail's tag, when it's
    /// in sight, or else the title's words.
    func place(of request: DetailRequest) -> NSRect {
        if case .field(let field) = request,
            let tag = (groups.flatMap(\.self) + afterTitle).lazy.compactMap({ $0 as? TagButton }).first(where: { $0.field == field && !$0.isHidden })
        {
            return convert(tag.cell?.imageRect(forBounds: tag.bounds) ?? tag.bounds, from: tag)
        }
        var words = title.bounds.insetBy(dx: RowLabel.textInset, dy: 0)
        words.size.width = min(words.width, title.naturalWidth)
        return convert(words, from: title)
    }

    @discardableResult override func place(width: CGFloat) -> CGFloat {
        guard let content else { return 0 }
        guard isTile else { return placeRow(width: width, depth: content.depth) }
        // Puts `label`'s first baseline where a line of `font` from `top` has its baseline.
        let set = { (label: RowLabel, font: NSFont, top: CGFloat, width: CGFloat, height: CGFloat) in
            label.frame = NSRect(x: -RowLabel.textInset, y: top + font.ascender - label.firstBaselineOffsetFromTop, width: width, height: height)
        }
        var trailing = width
        let showsTags = !groups.isEmpty && excerpt.isHidden
        for view in groups.joined() { view.isHidden = !showsTags }
        let left = RowStyle.textLeading
        let contentWidth = max(width - left, RowStyle.leastTextWidth)
        var y = ItemRowView.tileInset.height + Self.tileMargin
        if !task.isHidden {
            set(task, RowStyle.detail, y, contentWidth, task.height(at: contentWidth))
            task.frame.origin.x = left - RowLabel.textInset
            y += RowStyle.detailLine + RowStyle.detailsGap
        }
        let titleTop = y
        if !undo.isHidden {
            let size = undo.fittingSize
            trailing -= size.width
            undo.frame = NSRect(x: trailing, y: titleTop + (RowStyle.titleLine - size.height) / 2, width: size.width, height: size.height)
            trailing -= Spacing.small
        }
        if !raisedMark.isHidden {
            let size = raisedMark.image?.size ?? NSSize(width: RowStyle.markSize, height: RowStyle.markSize)
            trailing -= size.width
            raisedMark.frame = NSRect(
                x: trailing, y: titleTop + (RowStyle.titleLine - size.height) / 2, width: size.width, height: size.height)
            trailing -= Spacing.small
        }
        if !age.isHidden {
            let ageWidth = age.naturalWidth
            trailing -= ageWidth
            age.frame = NSRect(
                x: trailing, y: titleTop + RowStyle.title.ascender - age.firstBaselineOffsetFromTop, width: ageWidth,
                height: age.height(at: ageWidth))
            trailing -= Spacing.small
        }
        let bulletSize = bullet.image?.size ?? NSSize(width: RowStyle.markSize, height: RowStyle.markSize)
        bullet.isHidden = false
        bullet.frame = NSRect(
            x: (RowStyle.markWidth - bulletSize.width) / 2, y: titleTop + (RowStyle.titleLine - bulletSize.height) / 2,
            width: bulletSize.width, height: bulletSize.height)
        // On a tile, the age and marks sit beside the title alone, and its details run under them.
        let titleWidth = max(trailing - left, RowStyle.leastTextWidth)
        let titleLines = Self.titleLines(of: title, at: titleWidth)
        set(title, RowStyle.title, titleTop, titleWidth, min(title.height(at: titleWidth), RowStyle.titleLine * CGFloat(titleLines) + 4))
        title.frame.origin.x = left - RowLabel.textInset
        y += CGFloat(titleLines) * RowStyle.titleLine
        var detailRows = 0
        if showsTags {
            y += Self.tileTitleGap
            detailRows = placeGrid(y: y + RowStyle.detail.ascender - TagMetrics.baseline, end: width)
        } else if !excerpt.isHidden {
            y += RowStyle.detailsGap
            set(excerpt, RowStyle.detail, y, contentWidth, excerpt.height(at: contentWidth))
            excerpt.frame.origin.x = left - RowLabel.textInset
        }
        let height = Self.tileHeight(task: !task.isHidden, titleLines: titleLines, detailRows: detailRows)
        container.frame = NSRect(x: 0, y: 0, width: width, height: max(height, bounds.height))
        return height
    }

    /// Lays out a row by its form (`RowForm`): the task it's under on its line when it shows one,
    /// its title on one line, cut short, with its mark centred on it, who it's for after it on its
    /// baseline, then a flag when it's due today or its due date has passed, and its age, bubble and Undo at
    /// the line's end; then its tags on one line, leaving out those that don't fit, or the part of
    /// its notes search found. A row nested `depth` deep is indented a step for each.
    private func placeRow(width: CGFloat, depth: Int) -> CGFloat {
        let layout = form.layout(nested: depth > 0)
        let leading = CGFloat(depth) * RowStyle.textLeading
        let left = leading + RowStyle.textLeading
        // Puts `label`'s first baseline where a line of `font` from `top` has its baseline.
        let set = { (label: RowLabel, font: NSFont, top: CGFloat, x: CGFloat, width: CGFloat) in
            label.frame = NSRect(
                x: x - RowLabel.textInset, y: top + font.ascender - label.firstBaselineOffsetFromTop, width: width + RowLabel.textInset,
                height: label.height(at: width + RowLabel.textInset))
        }
        if let top = layout.task { set(task, RowStyle.detail, top, left, max(width - left, RowStyle.leastTextWidth)) }
        let titleTop = layout.title
        var trailing = width
        if !undo.isHidden {
            let size = undo.fittingSize
            trailing -= size.width
            undo.frame = NSRect(x: trailing, y: titleTop + (RowStyle.titleLine - size.height) / 2, width: size.width, height: size.height)
            trailing -= Spacing.small
        }
        if !raisedMark.isHidden {
            let size = raisedMark.image?.size ?? NSSize(width: RowStyle.markSize, height: RowStyle.markSize)
            trailing -= size.width
            raisedMark.frame = NSRect(
                x: trailing, y: titleTop + (RowStyle.titleLine - size.height) / 2, width: size.width, height: size.height)
            trailing -= Spacing.small
        }
        if !age.isHidden {
            let ageWidth = age.naturalWidth
            trailing -= ageWidth
            set(age, RowStyle.figures, titleTop + RowStyle.title.ascender - RowStyle.figures.ascender, trailing, ageWidth)
            trailing -= Spacing.small
        }
        let bulletSize = bullet.image?.size ?? NSSize(width: RowStyle.markSize, height: RowStyle.markSize)
        bullet.isHidden = false
        bullet.frame = NSRect(
            x: leading + (RowStyle.markWidth - bulletSize.width) / 2, y: titleTop + (RowStyle.titleLine - bulletSize.height) / 2,
            width: bulletSize.width, height: bulletSize.height)
        let lineWidth = max(trailing - left, RowStyle.leastTextWidth)
        // Tags on the title's line, their words on its baseline.
        let tagsTop = titleTop + RowStyle.title.ascender - RowStyle.detail.ascender
        let tagsWidth = { (tags: [NSView]) in
            tags.map { ($0 as? TagButton)?.ink.width ?? 0 }.reduce(0, +) + CGFloat(max(tags.count - 1, 0)) * TagMetrics.groupGap
        }
        let flagRoom = flag.isHidden ? 0 : Self.flagWidth + Spacing.small
        let afterWidth = (afterTitle.isEmpty ? 0 : tagsWidth(afterTitle) + Spacing.small) + flagRoom
        let titleWidth = min(title.naturalWidth, max(trailing - left - afterWidth, RowStyle.leastTextWidth))
        set(title, RowStyle.title, titleTop, left, titleWidth)
        var end = left + min(title.naturalWidth - 2 * RowLabel.textInset, titleWidth)
        if !afterTitle.isEmpty {
            let start = end + Spacing.small
            TagMetrics.place(afterTitle.map { [$0] }, left: start, top: tagsTop, room: max(trailing - flagRoom - start, 0))
            end = start + tagsWidth(afterTitle)
        }
        // The flag ends the title's line, after who it's for.
        if !flag.isHidden {
            let size = flag.image?.size ?? .zero
            flag.frame = NSRect(
                x: min(end + Spacing.small, trailing - size.width), y: titleTop + (RowStyle.titleLine - size.height) / 2, width: size.width,
                height: size.height)
        }

        let showsTags = !groups.isEmpty && excerpt.isHidden
        for view in groups.joined() { view.isHidden = !showsTags }
        if let top = layout.details {
            if showsTags {
                TagMetrics.place(groups, left: left, top: top, room: lineWidth)
            } else if !excerpt.isHidden {
                set(excerpt, RowStyle.detail, top, left, lineWidth)
            }
        }
        container.frame = NSRect(x: 0, y: 0, width: width, height: max(layout.height, bounds.height))
        return layout.height
    }

    /// Lays out a tile's tag groups one to a line from `y`, ending at `end`: each line's first
    /// tag with its symbol hung in the circle's column (`TagMetrics.hangingColumn`) and its words
    /// where the title starts, any others after it, their words cut short to what's left of the
    /// line, and a tag left out when it doesn't fit. Gives back how many lines they take.
    private func placeGrid(y top: CGFloat, end: CGFloat) -> Int {
        let column = TagMetrics.hangingColumn
        for (row, cell) in groups.enumerated() {
            var x = RowStyle.markWidth / 2 - column / 2
            for (index, view) in cell.enumerated() {
                guard let tag = view as? TagButton else {
                    view.isHidden = true
                    continue
                }
                tag.symbolColumn = index == 0 ? column : TagMetrics.symbolColumn
                tag.frame = NSRect(origin: .zero, size: tag.fit())
                // Where the tag's symbol column starts inside it.
                let inside = (tag.cell?.imageRect(forBounds: tag.bounds).midX ?? 0) - (tag.symbolColumn ?? 0) / 2
                guard let size = tag.fit(within: end - x + inside) else {
                    tag.isHidden = true
                    continue
                }
                tag.frame = NSRect(
                    x: x - inside, y: top + CGFloat(row) * (RowStyle.detailLine + RowStyle.detailsGap), width: size.width, height: size.height)
                x = tag.frame.maxX + TagMetrics.tagGap
            }
        }
        return groups.count
    }

}
