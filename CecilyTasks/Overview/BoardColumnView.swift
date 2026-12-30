import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// One column of the Overview, with a line after it: open, its heading over its table of tiles;
/// folded, a strip down the board (`FoldedColumnView`). It's as wide as the board gives it,
/// its line included.
final class BoardColumnView: NSView {
    let place: BoardColumnPlace
    let table = ItemTableController()
    var fold: () -> Void = {} { didSet { header.fold = fold } }
    var open: () -> Void = {} { didSet { strip.open = open } }
    var newItem: () -> Void = {} { didSet { header.newItem = newItem } }
    var todayLimit: () -> Int = { 0 } { didSet { header.todayLimit = todayLimit } }
    var setTodayLimit: (Int) -> Void = { _ in } { didSet { header.setTodayLimit = setTodayLimit } }
    var dropOnStrip: ([ItemsDrag]) -> Bool = { _ in false } { didSet { strip.drop = dropOnStrip } }
    var canDropOnStrip: ([UUID]) -> Bool = { _ in false } { didSet { strip.canDrop = canDropOnStrip } }

    private let header: BoardHeaderView
    private let strip: FoldedColumnView
    private let opened = NSView()
    private var width: NSLayoutConstraint?

    init(place: BoardColumnPlace) {
        self.place = place
        header = BoardHeaderView(place: place)
        strip = FoldedColumnView(place: place)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let line = NSBox()
        line.boxType = .separator
        let scroll = table.scrollView
        for part in [header, scroll] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            opened.addSubview(part)
        }
        for part in [opened, strip, line] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        let width = widthAnchor.constraint(equalToConstant: OverviewController.leastColumnWidth + 1)
        self.width = width
        NSLayoutConstraint.activate([
            width,
            header.topAnchor.constraint(equalTo: opened.topAnchor), header.leadingAnchor.constraint(equalTo: opened.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: opened.trailingAnchor),
            // The line under the headings is the board's, behind the columns.
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 1), scroll.bottomAnchor.constraint(equalTo: opened.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: opened.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: opened.trailingAnchor),
            opened.topAnchor.constraint(equalTo: topAnchor), opened.bottomAnchor.constraint(equalTo: bottomAnchor),
            opened.leadingAnchor.constraint(equalTo: leadingAnchor), opened.trailingAnchor.constraint(equalTo: line.leadingAnchor),
            strip.topAnchor.constraint(equalTo: topAnchor), strip.bottomAnchor.constraint(equalTo: bottomAnchor),
            strip.leadingAnchor.constraint(equalTo: leadingAnchor), strip.trailingAnchor.constraint(equalTo: line.leadingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor), line.widthAnchor.constraint(equalToConstant: 1),
        ])
        opened.setAccessibilityElement(true)
        opened.setAccessibilityRole(.group)
        opened.setAccessibilityLabel(place.title)
        opened.setAccessibilityIdentifier("overview.\(place.id)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from an archive")
    }

    /// Shows the column open or folded, `width` wide with its line, with `count` items against
    /// its `limit`, 0 for none.
    func show(isOpen: Bool, count: Int, limit: Int, width: CGFloat) {
        opened.isHidden = !isOpen
        strip.isHidden = isOpen
        if self.width?.constant != width { self.width?.constant = width }
        if isOpen {
            header.show(count: count, limit: limit)
        } else {
            strip.show(count: count, limit: limit)
        }
    }
}

/// How many a column holds, against its limit when it has one, in the caution colour once it
/// holds more; nil when there's nothing to say.
@MainActor
private func countText(_ count: Int, limit: Int) -> (text: String, color: NSColor)? {
    BoardColumnPlace.counted(count, limit: limit).map { ($0.text, $0.isOver ? NSColor(Color.caution) : .secondaryLabelColor) }
}

/// A column's heading above its tiles, on the header strip across the board, as the filter
/// bars are, with a line under it: its symbol where their text starts, its name,
/// and at the end how many it holds, against its limit when it has one, in the caution colour once
/// it holds more, and a + that starts a new item in the column; and before its symbol, a chevron
/// that folds it. Today's has its limit in its context menu, as View ▸ Limit Today has it.
final class BoardHeaderView: NSView, NSMenuDelegate {
    /// How tall a heading is: a line of the section role, 20 points for its buttons, with room
    /// above and below.
    static let height: CGFloat = 20 + 2 * Spacing.medium

    let place: BoardColumnPlace
    var fold: () -> Void = {}
    var newItem: () -> Void = {}
    var todayLimit: () -> Int = { 0 }
    var setTodayLimit: (Int) -> Void = { _ in }
    private let count = NSTextField(labelWithString: "")

    init(place: BoardColumnPlace) {
        self.place = place
        super.init(frame: .zero)
        let box = NSBox()
        box.boxType = .custom
        box.borderWidth = 0
        box.fillColor = ItemRowView.card
        let chevron = NSButton(
            image: RowStyle.symbol("chevron.down", size: RowStyle.chevronSize, label: "Fold \(place.title)") ?? NSImage(), target: self,
            action: #selector(foldColumn))
        chevron.isBordered = false
        chevron.contentTintColor = .secondaryLabelColor
        chevron.toolTip = "Fold \(place.title)"
        let symbol = NSImageView(image: NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil) ?? NSImage())
        symbol.symbolConfiguration = .init(pointSize: NSFont.text(.section).pointSize, weight: .regular)
        symbol.contentTintColor = .secondaryLabelColor
        let name = NSTextField(labelWithString: place.title)
        name.font = .text(.section)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .figures(.detail)
        count.textColor = .secondaryLabelColor
        let plus = NSButton(
            image: NSImage(systemSymbolName: "plus", accessibilityDescription: place.newItemName) ?? NSImage(), target: self,
            action: #selector(addItem))
        plus.isBordered = false
        plus.contentTintColor = .secondaryLabelColor
        plus.toolTip = place.newItemName
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [chevron, symbol, name, spacer, count, plus])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 0
        row.setCustomSpacing(Spacing.tight, after: chevron)
        row.setCustomSpacing(Spacing.small, after: symbol)
        row.setCustomSpacing(Spacing.small, after: spacer)
        row.setCustomSpacing(Spacing.tight, after: count)
        for part in [box, row] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: topAnchor), box.bottomAnchor.constraint(equalTo: bottomAnchor),
            box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: OverviewController.margin - FoldChevron.width - Spacing.tight),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -OverviewController.margin),
            chevron.widthAnchor.constraint(equalToConstant: FoldChevron.width), chevron.heightAnchor.constraint(equalToConstant: 20),
            plus.widthAnchor.constraint(greaterThanOrEqualToConstant: 20), plus.heightAnchor.constraint(greaterThanOrEqualToConstant: 20),
        ])
        if place == .items(.today) {
            let menu = NSMenu()
            menu.delegate = self
            self.menu = menu
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from an archive")
    }

    func show(count: Int, limit: Int) {
        let counted = countText(count, limit: limit)
        self.count.isHidden = counted == nil
        self.count.stringValue = counted?.text ?? ""
        self.count.textColor = counted?.color ?? .secondaryLabelColor
        self.count.setAccessibilityValueDescription(counted?.color == .secondaryLabelColor || counted == nil ? "" : "More than the limit")
    }

    @objc private func foldColumn() { fold() }
    @objc private func addItem() { newItem() }

    /// Today's limits, the one chosen ticked.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title: "Limit Today"))
        let chosen = todayLimit()
        for limit in [0] + AppModel.todayLimits {
            let item = NSMenuItem(title: ListChoices.todayLimitName(limit), action: #selector(chooseLimit(_:)), keyEquivalent: "")
            item.target = self
            item.tag = limit
            item.state = limit == chosen ? .on : .off
            menu.addItem(item)
        }
    }

    @objc private func chooseLimit(_ item: NSMenuItem) { setTodayLimit(item.tag) }
}

/// A folded column of the Overview, a strip down the board on the headings' white: its chevron,
/// its symbol, its count, in the caution colour once it holds more than its limit, and its name
/// reading down. A click anywhere on it opens the column, and tiles dropped on it move there, as
/// onto the column, at its top, with the strip outlined while they're over it.
final class FoldedColumnView: NSView {
    let place: BoardColumnPlace
    var open: () -> Void = {}
    var drop: ([ItemsDrag]) -> Bool = { _ in false }
    var canDrop: ([UUID]) -> Bool = { _ in false }
    private let box = NSBox()
    private let count = NSTextField(labelWithString: "")
    private var isTargeted = false {
        didSet { showTarget() }
    }

    init(place: BoardColumnPlace) {
        self.place = place
        super.init(frame: .zero)
        box.boxType = .custom
        box.fillColor = ItemRowView.card
        box.borderWidth = 0
        box.borderColor = DropLook.outline
        let chevron = NSImageView(image: RowStyle.symbol("chevron.right", size: RowStyle.chevronSize) ?? NSImage())
        chevron.contentTintColor = .secondaryLabelColor
        let symbol = NSImageView(image: NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil) ?? NSImage())
        symbol.symbolConfiguration = .init(pointSize: NSFont.text(.section).pointSize, weight: .regular)
        symbol.contentTintColor = .secondaryLabelColor
        count.font = .figures(.detail)
        count.alignment = .center
        let name = DownwardLabel(place.title)
        let column = NSStackView(views: [chevron, symbol, count, name])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = Spacing.small
        for part in [box, column] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: topAnchor), box.bottomAnchor.constraint(equalTo: bottomAnchor),
            box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: Spacing.medium),
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            chevron.heightAnchor.constraint(equalToConstant: 20),
        ])
        toolTip = "Show \(place.title)"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Show \(place.title)")
        setAccessibilityIdentifier("overview.\(place.id).folded")
        registerForDraggedTypes([ItemsDrag.pasteboardType])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from an archive")
    }

    func show(count: Int, limit: Int) {
        let counted = countText(count, limit: limit)
        self.count.isHidden = counted == nil
        self.count.stringValue = count.formatted()
        self.count.textColor = counted?.color ?? .secondaryLabelColor
        setAccessibilityValue(count > 0 ? "\(count.formatted()) items" : "")
    }

    override func mouseDown(with event: NSEvent) { open() }

    override func accessibilityPerformPress() -> Bool {
        open()
        return true
    }

    private func showTarget() {
        box.fillColor = isTargeted ? DropLook.fill : ItemRowView.card
        box.borderWidth = isTargeted ? DropLook.outlineWidth : 0
    }

    private func drags(in info: NSDraggingInfo) -> [ItemsDrag] {
        ItemsDrag.read(from: info.draggingPasteboard)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let takes = canDrop(drags(in: sender).flatMap(\.ids))
        isTargeted = takes
        return takes ? .move : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isTargeted = false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isTargeted = false
        return drop(drags(in: sender))
    }
}

/// A line of text in the section role, turned to read down, 20 points wide and 160 tall.
private final class DownwardLabel: NSView {
    private let text: NSAttributedString

    init(_ string: String) {
        text = NSAttributedString(string: string, attributes: [.font: NSFont.text(.section), .foregroundColor: NSColor.labelColor])
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 20), heightAnchor.constraint(equalToConstant: 160)])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from an archive")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let size = text.size()
        context.saveGState()
        context.translateBy(x: bounds.midX + size.height / 2, y: (bounds.height - size.width) / 2)
        context.rotate(by: .pi / 2)
        text.draw(at: .zero)
        context.restoreGState()
    }
}
