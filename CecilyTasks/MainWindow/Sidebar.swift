import AppKit
import CecilyKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// What a list's row in the sidebar shows.
struct SidebarRow: Equatable {
    let page: Page
    /// The key that goes to it, shown after its name; nil when keys aren't shown.
    let key: String?
    /// Its count at the right; 0 for none.
    let count: Int
    /// Whether it has something past its due date, shown as a red dot at the right.
    var overdue = false
    /// In the weekly review, whether it's been reviewed; nil outside a review, and for a list
    /// that isn't reviewed.
    let reviewed: Bool?
}

/// The Mac's sidebar: an AppKit source list of the lists, in groups with a line between them.
/// Its selection is the list showing; choosing a row calls `choose`. Rows dragged onto a list
/// they can go to are dropped there, with the Mac's own highlight on the row.
struct Sidebar: NSViewRepresentable {
    let rows: [SidebarRow]
    let selection: Page
    let model: AppModel
    let choose: (Page) -> Void

    /// The lists a line comes after: the Overview; planned work, Agenda and Waiting; what's still to
    /// plan, the Inbox, Tasks and Someday; and reference, Notes, Meetings and the Journal.
    static let groupEnds: Set<Page> = [.waiting, .someday, .journal]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSScrollView {
        let table = NSTableView()
        table.style = .sourceList
        table.rowSizeStyle = .default
        table.headerView = nil
        table.backgroundColor = .clear
        let column = NSTableColumn(identifier: Coordinator.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.registerForDraggedTypes([Coordinator.dragType])
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        context.coordinator.table = table
        context.coordinator.update(self)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: NSViewRepresentableContext<Self>) {
        context.coordinator.update(self)
    }

    /// The room it's offered, and no less than its smallest: as wide as its widest row could be, each list with its key and a count of
    /// three digits whether they show or not, so it doesn't change with them, with the room the
    /// table keeps around a row's cell; and as tall as its rows under the toolbar.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: NSViewRepresentableContext<Self>) -> CGSize? {
        guard let table = context.coordinator.table, table.numberOfRows > 0 else { return nil }
        let sample = SidebarCell()
        let widest =
            Page.allCases.map { page in
                sample.show(
                    SidebarRow(page: page, key: "⌘8", count: 999, reviewed: nil))
                return sample.fittingSize.width
            }
            .max() ?? 0
        let around = table.rect(ofRow: 0).width - table.frameOfCell(atColumn: 0, row: 0).width
        let height = (0..<table.numberOfRows).map { table.rect(ofRow: $0).height + table.intercellSpacing.height }.reduce(0, +)
        let smallest = CGSize(width: ceil(widest + around), height: ceil(height + scroll.contentInsets.top + scroll.contentInsets.bottom))
        return CGSize(width: max(proposal.width ?? 0, smallest.width), height: max(proposal.height ?? 0, smallest.height))
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let column = NSUserInterfaceItemIdentifier("list")
        static let dragType = ItemsDrag.pasteboardType

        weak var table: NSTableView?
        private var sidebar: Sidebar?
        /// The table's rows: a list's, or nil for a line between groups.
        private var items: [SidebarRow?] = []
        /// Set while the selection is being made to match the list showing, which isn't a choice.
        private var isMatching = false
        /// The items being dragged, read once for each drag.
        private var dragged: (sequence: Int, items: [Item])?

        func update(_ sidebar: Sidebar) {
            self.sidebar = sidebar
            let items = sidebar.rows.flatMap { row -> [SidebarRow?] in Sidebar.groupEnds.contains(row.page) ? [row, nil] : [row] }
            if items != self.items {
                self.items = items
                table?.reloadData()
            }
            match(sidebar.selection)
        }

        /// Selects the row of the list showing.
        private func match(_ page: Page) {
            guard let table, let row = items.firstIndex(where: { $0?.page == page }), table.selectedRow != row else { return }
            isMatching = true
            table.selectRowIndexes([row], byExtendingSelection: false)
            isMatching = false
        }

        private func page(at row: Int) -> Page? {
            items.indices.contains(row) ? items[row]?.page : nil
        }

        // MARK: Rows

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let item = items[row] else { return SidebarLine() }
            let cell = tableView.makeView(withIdentifier: SidebarCell.identifier, owner: nil) as? SidebarCell ?? SidebarCell()
            cell.show(item) { [weak self] in self?.sidebar?.model.toggleReviewed(item.page) }
            return cell
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            items[row] == nil ? SidebarLine.height : tableView.rowHeight
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            items[row] != nil
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isMatching, let table, let page = page(at: table.selectedRow) else { return }
            sidebar?.choose(page)
        }

        // MARK: Drops

        func tableView(
            _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            let under = tableView.row(at: tableView.convert(info.draggingLocation, from: nil))
            guard let sidebar, let page = page(at: under), let action = page.dropAction,
                sidebar.model.can(action, items(in: info))
            else { return [] }
            tableView.setDropRow(under, dropOperation: .on)
            return .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            guard let sidebar, let page = page(at: row) else { return false }
            return sidebar.model.drop(drags(in: info), on: page)
        }

        /// The items `info` drags, read from its pasteboard once for each drag.
        private func items(in info: NSDraggingInfo) -> [Item] {
            if let dragged, dragged.sequence == info.draggingSequenceNumber { return dragged.items }
            let found = sidebar?.model.items(drags(in: info)) ?? []
            dragged = (info.draggingSequenceNumber, found)
            return found
        }

        private func drags(in info: NSDraggingInfo) -> [ItemsDrag] {
            ItemsDrag.read(from: info.draggingPasteboard)
        }
    }
}

/// A list's row in the sidebar: its symbol, or the review's mark, which ticks it, its name and
/// key, and at the right its count, or a red dot for something overdue, the key and
/// count at the size the sidebar gives the name.
private final class SidebarCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SidebarCell")

    private let symbol = NSImageView()
    private let mark = NSButton()
    private var toggleMark: (() -> Void)?
    private var isReviewed = false
    private let name = NSTextField(labelWithString: "")
    private let key = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private let overdue = NSImageView()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        imageView = symbol
        textField = name
        key.textColor = .tertiaryLabelColor
        key.setAccessibilityElement(false)
        count.textColor = .secondaryLabelColor
        count.font = .monospacedDigitSystemFont(ofSize: Self.countSize(beside: NSFont.systemFontSize), weight: .regular)
        count.alignment = .right
        for label in [name, key] { label.lineBreakMode = .byTruncatingTail }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        key.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        overdue.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Overdue")?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .regular))
        overdue.contentTintColor = NSColor(Color.problem)
        overdue.setContentCompressionResistancePriority(.required, for: .horizontal)
        mark.isBordered = false
        mark.imagePosition = .imageOnly
        mark.title = ""
        mark.target = self
        mark.action = #selector(markClicked(_:))
        for view in [symbol, mark, name, key, count, overdue] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            symbol.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.hairline),
            symbol.widthAnchor.constraint(equalToConstant: 20),
            symbol.centerYAnchor.constraint(equalTo: centerYAnchor),
            mark.centerXAnchor.constraint(equalTo: symbol.centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: 20),
            mark.heightAnchor.constraint(equalToConstant: 20),
            name.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: Spacing.small),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
            key.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: Spacing.small),
            key.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
            count.leadingAnchor.constraint(greaterThanOrEqualTo: key.trailingAnchor, constant: Spacing.tight),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.tight),
            count.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
            overdue.leadingAnchor.constraint(greaterThanOrEqualTo: key.trailingAnchor, constant: Spacing.tight),
            overdue.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.tight),
            overdue.centerYAnchor.constraint(equalTo: name.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// A count's size beside a name of `size`: a detail's to a row's title.
    private static func countSize(beside size: CGFloat) -> CGFloat {
        (size * RowStyle.detail.pointSize / RowStyle.title.pointSize).rounded()
    }

    override func layout() {
        let size = name.font?.pointSize ?? NSFont.systemFontSize
        if key.font?.pointSize != size { key.font = .systemFont(ofSize: size) }
        let countSize = Self.countSize(beside: size)
        if count.font?.pointSize != countSize { count.font = .monospacedDigitSystemFont(ofSize: countSize, weight: .regular) }
        super.layout()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { tintMark() }
    }

    private func tintMark() {
        mark.contentTintColor =
            backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : isReviewed ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func markClicked(_ sender: NSButton) {
        toggleMark?()
    }

    func show(_ row: SidebarRow, toggleMark: (() -> Void)? = nil) {
        name.stringValue = row.page.rawValue
        key.stringValue = row.key ?? ""
        count.stringValue = row.count > 0 ? "\(row.count)" : ""
        count.setAccessibilityLabel(row.count > 0 ? "\(row.count) items" : nil)
        overdue.isHidden = !row.overdue
        self.toggleMark = toggleMark
        symbol.isHidden = row.reviewed != nil
        mark.isHidden = row.reviewed == nil
        if let reviewed = row.reviewed {
            isReviewed = reviewed
            mark.image = NSImage(
                systemSymbolName: reviewed ? "checkmark.circle.fill" : "circle",
                accessibilityDescription: reviewed ? "Reviewed" : "Not reviewed yet")
            mark.toolTip = reviewed ? "Mark \(row.page.rawValue) as not reviewed" : "Mark \(row.page.rawValue) as reviewed"
            tintMark()
        } else {
            symbol.image = NSImage(systemSymbolName: row.page.symbol, accessibilityDescription: nil)
            symbol.contentTintColor = nil
        }
    }
}

/// The line between groups of lists in the sidebar.
private final class SidebarLine: NSView {
    static let height: CGFloat = 9

    init() {
        super.init(frame: .zero)
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }
}
