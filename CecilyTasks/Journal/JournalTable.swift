import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// How a journal's rows are drawn: whose journal it is, its words, how many lines added to the
/// notes are shown, and how far it's zoomed.
struct JournalLook: Equatable {
    /// The item whose journal it is; nil for days'.
    var owner: UUID?
    var words: JournalWords
    /// How many lines added to the notes are shown before the rest are counted, when that hides
    /// three or more; nil for all.
    var notesShown: Int?
    /// How far notes are zoomed on this Mac, which the journal's text follows.
    var scale: CGFloat
}

/// A journal as a table, in one measure (`JournalRowView` draws each row): its rows are selected
/// as a list's are, with a click, ⇧-click, ⌘-click, the arrow keys and Select All. Copy copies
/// the rows selected as text, and Delete deletes the written entries among them, as one step that
/// can be undone. A double-click or Return opens a written entry in a window of its own to edit
/// (`JournalEntryWindows`), and opens the item
/// another row is about. Its menu has the same, and opens the items a row is about. It scrolls.
/// Days' journals show the first three lines added to an item's notes; an item's shows them all.
/// One that `startsAtEnd` opens scrolled to its last row. One that `followsEntries` keeps its last row
/// in sight as rows come after it while it's scrolled to the end, and shows an entry just written
/// wherever it lands.
/// One that `fillsPage` is drawn as a list page's table is: inset, its selection
/// rounded, with the same room on each side of its rows.
struct JournalTable: NSViewRepresentable {
    let rows: [JournalRow]
    let kind: JournalKind
    var fillsPage = false
    var startsAtEnd = false
    var followsEntries = false
    /// Holds the table, for a filter bar over it to line up with its rows.
    var aligned: AlignedTable?
    @Environment(AppModel.self) private var model
    @AppStorage(MarkdownWebEditor.zoomKey) private var zoom = NotesZoom.actualSize

    private var look: JournalLook {
        let notesShown: Int? = if case .item = kind { nil } else { 3 }
        return JournalLook(
            owner: kind.owner, words: JournalWords(year: model.today.year, calendar: .current), notesShown: notesShown,
            scale: NotesZoom.clamped(zoom))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSScrollView {
        let table = JournalTableView()
        table.style = fillsPage ? .inset : .plain
        table.headerView = nil
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsTypeSelect = false
        table.intercellSpacing = NSSize(width: fillsPage ? Spacing.medium * 2 : 0, height: 0)
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        let column = NSTableColumn(identifier: Coordinator.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.coordinator = context.coordinator
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = context.coordinator
        table.menu = menu
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.horizontalScrollElasticity = .none
        context.coordinator.table = table
        aligned?.table = table
        context.coordinator.update(self, model: model, look: look)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: NSViewRepresentableContext<Self>) {
        context.coordinator.update(self, model: model, look: look)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        static let column = NSUserInterfaceItemIdentifier("journal")
        private static let cell = NSUserInterfaceItemIdentifier("journal-row")

        weak var table: NSTableView?
        private(set) var rows: [JournalRow] = []
        private var look: JournalLook?
        private weak var model: AppModel?
        private var heights: [String: CGFloat] = [:]
        private var measuredWidth: CGFloat = 0
        private let sizer = NSHostingController(rootView: AnyView(EmptyView()))

        /// Takes the table's rows and how they're drawn, measuring again only the rows whose
        /// content or look changed: every row for a new look, and the entries starting and ending
        /// being edited.
        func update(_ view: JournalTable, model: AppModel, look: JournalLook) {
            guard let table else { return }
            let old = rows
            let isAtEnd = old.isEmpty ? view.startsAtEnd : view.followsEntries && isScrolledToEnd(table)
            let followsEnd = isAtEnd && view.rows.last?.id != old.last?.id
            let oldIDs = Set(old.map(\.id))
            let written = view.rows.filter { row in
                row.writtenID != nil && !oldIDs.contains(row.id) && row.at.map { -$0.timeIntervalSinceNow < 60 } == true
            }
            let shown = view.followsEntries && !old.isEmpty && written.count == 1 ? written[0].id : nil
            let isNewLook = look != self.look
            var remeasured = Set<String>()
            self.model = model
            self.look = look
            rows = view.rows
            let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            remeasured.formUnion(rows.filter { before[$0.id] != $0 }.map(\.id))
            if isNewLook { heights.removeAll() }
            for id in remeasured { heights[id] = nil }
            if old.map(\.id) == rows.map(\.id) {
                let changed = isNewLook ? IndexSet(rows.indices) : IndexSet(rows.indices.filter { remeasured.contains(rows[$0].id) })
                guard !changed.isEmpty else { return }
                let visible = table.rows(in: table.visibleRect)
                for index in changed where NSLocationInRange(index, visible) {
                    (table.view(atColumn: 0, row: index, makeIfNecessary: false) as? JournalCell)?.show(rowView(rows[index]))
                }
                table.noteHeightOfRows(withIndexesChanged: changed)
            } else {
                let selected = Set(table.selectedRowIndexes.compactMap { old.indices.contains($0) ? old[$0].id : nil })
                table.reloadData()
                let indexes = IndexSet(rows.indices.filter { selected.contains(rows[$0].id) })
                table.selectRowIndexes(indexes, byExtendingSelection: false)
            }
            if let index = shown.flatMap({ id in rows.firstIndex { $0.id == id } }) ?? (followsEnd && !rows.isEmpty ? rows.count - 1 : nil) {
                DispatchQueue.main.async { [weak table] in
                    guard let table, index < table.numberOfRows else { return }
                    table.scrollRowToVisible(index)
                }
            }
        }

        /// Whether the table shows its last row's foot.
        private func isScrolledToEnd(_ table: NSTableView) -> Bool {
            guard let clip = table.enclosingScrollView?.contentView else { return true }
            return clip.bounds.maxY >= table.frame.height - 1
        }

        private func rowView(_ row: JournalRow) -> AnyView {
            guard let model, let look else { return AnyView(EmptyView()) }
            return AnyView(
                StoreContent(model: model, rebuildsForOutsideSaves: false) {
                    JournalRowView(row: row, look: look)
                        .environment(
                            \.openURL,
                            OpenURLAction { url in
                                guard let link = NoteLink(url.absoluteString) else { return .systemAction }
                                model.openFromJournal(link)
                                return .handled
                            })
                })
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let cell = tableView.makeView(withIdentifier: Self.cell, owner: nil) as? JournalCell ?? JournalCell(identifier: Self.cell)
            cell.show(rowView(rows[row]))
            return cell
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            let width = tableView.tableColumns.first?.width ?? tableView.bounds.width
            if width != measuredWidth, !tableView.inLiveResize {
                measuredWidth = width
                heights.removeAll()
            }
            let item = rows[row]
            if let height = heights[item.id] { return height }
            sizer.rootView = rowView(item)
            let height = max(1, ceil(sizer.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height))
            heights[item.id] = height
            return height
        }

        /// Measures the rows again at the table's new width, once a live resize has ended.
        func tableViewColumnDidResize(_ notification: Notification) {
            guard let table, !table.inLiveResize else { return }
            resizeEnded()
        }

        /// Measures the rows again at the column's width, when it's changed since they were.
        func resizeEnded() {
            guard let table, let width = table.tableColumns.first?.width, width != measuredWidth else { return }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
        }

        func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
            IndexSet(proposed.filter { rows.indices.contains($0) && rows[$0].isSelectable })
        }

        @objc func doubleClicked() {
            guard let table, table.clickedRow >= 0 else { return }
            open(table.clickedRow)
        }

        /// Edits the written entry at `index`, or opens the item it's about.
        func open(_ index: Int) {
            guard rows.indices.contains(index), let model else { return }
            if let id = rows[index].writtenID {
                model.editEntry(id)
            } else if case let items = openable(rows[index]), items.count == 1 {
                model.openFromJournal(.item(items[0].itemID))
            }
        }

        /// The items a row is about that can be opened from it: not gone, and not the journal's own.
        private func openable(_ row: JournalRow) -> [JournalGroup] {
            row.groups.filter { !$0.isGone && $0.itemID != look?.owner }
        }

        /// The rows a command acts on: those selected, or the one clicked when it isn't among them.
        private func acted(clicked: Int) -> [Int] {
            guard let table else { return [] }
            if clicked >= 0, !table.selectedRowIndexes.contains(clicked) { return rows[clicked].isSelectable ? [clicked] : [] }
            return Array(table.selectedRowIndexes)
        }

        var canDelete: Bool { !writtenIDs(acted(clicked: -1)).isEmpty }

        private func writtenIDs(_ indexes: [Int]) -> [UUID] {
            indexes.compactMap { rows.indices.contains($0) ? rows[$0].writtenID : nil }
        }

        func copy(_ indexes: [Int]? = nil) {
            let chosen = (indexes ?? acted(clicked: -1)).filter { rows.indices.contains($0) }
            guard !chosen.isEmpty else { return }
            guard let words = look?.words else { return }
            let text = chosen.map { rows[$0].text(words: words) }.joined(separator: "\n\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }

        func delete(_ indexes: [Int]? = nil) {
            let ids = writtenIDs(indexes ?? acted(clicked: -1))
            guard !ids.isEmpty, let model else { return }
            model.deleteEntries(ids)
        }

        /// The row's menu: Edit for a written entry, the items it's about to open, Copy and Delete,
        /// for the rows selected, or the one clicked when it isn't among them, then Select All;
        /// below the rows, Select All alone.
        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let table else { return menu.removeAllItems() }
            let indexes = table.clickedRow >= 0 ? acted(clicked: table.clickedRow) : []
            var entries: [RowMenuItem] = []
            if indexes.count == 1 {
                let index = indexes[0]
                if rows[index].writtenID != nil {
                    entries.append(.button("Edit") { [weak self] in self?.open(index) })
                }
                for group in openable(rows[index]) {
                    entries.append(.button("Open “\(group.displayTitle)”") { [weak self] in self?.model?.openFromJournal(.item(group.itemID)) })
                }
                entries.append(.separator)
            }
            if !indexes.isEmpty {
                entries.append(.button("Copy") { [weak self] in self?.copy(indexes) })
                entries.append(.button("Delete", isEnabled: !writtenIDs(indexes).isEmpty) { [weak self] in self?.delete(indexes) })
                entries.append(.separator)
            }
            entries.append(
                .button("Select All", isEnabled: rows.contains(where: \.isSelectable)) { [weak table] in
                    guard let table else { return }
                    table.window?.makeFirstResponder(table)
                    table.selectAll(nil)
                })
            RowMenuItem.fill(menu, with: entries)
        }
    }
}

/// A journal's table: Return edits or opens the one row selected, Delete deletes the written
/// entries among those selected, and Copy copies them as text.
final class JournalTableView: ListTableView {
    weak var coordinator: JournalTable.Coordinator?

    override func openSelected() {
        if selectedRowIndexes.count == 1 { coordinator?.open(selectedRow) }
    }

    override func deleteSelected() { coordinator?.delete() }
    override func copySelected() { coordinator?.copy() }
    override var canDelete: Bool { coordinator?.canDelete ?? false }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        coordinator?.resizeEnded()
    }
}

/// A journal row's cell: the row's SwiftUI view, filling it.
final class JournalCell: NSTableCellView {
    private let hosting = NSHostingView(rootView: AnyView(EmptyView()))
    private var content = AnyView(EmptyView())

    /// Emphasized while its row is selected in the table in front, when the row's text is drawn
    /// in the selection's text colour.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            if backgroundStyle != oldValue { showContent() }
        }
    }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    func show(_ view: AnyView) {
        content = view
        showContent()
    }

    private func showContent() {
        let prominence: BackgroundProminence = backgroundStyle == .emphasized ? .increased : .standard
        hosting.rootView = AnyView(content.environment(\.backgroundProminence, prominence))
    }
}

/// The table a filter bar lines up with, kept as it's made, as the table under the bar can be made
/// again.
@MainActor
final class AlignedTable {
    weak var table: NSTableView?

    /// Where the table's rows' content starts and ends, in the window's coordinates.
    var rowEdges: ClosedRange<CGFloat>? {
        guard let table else { return nil }
        return table.contentEdges(row: table.numberOfRows > 0 ? 0 : nil)
    }
}
