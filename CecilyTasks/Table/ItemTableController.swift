import AppKit
import CecilyKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// Shows an `ItemTableList` in an AppKit table, in its own scroll view, and acts on the table's
/// selection, menu, drags and drops.
@MainActor final class ItemTableController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    static let column = NSUserInterfaceItemIdentifier("item")
    static let dragType = ItemsDrag.pasteboardType
    static let dataTypes = [UTType.jpeg, .heic, .gif].map { NSPasteboard.PasteboardType($0.identifier) }

    /// A row of the table: a part's heading, or an item's row in a part, as an item can be in
    /// more than one.
    enum Entry: Hashable, Sendable {
        case header(String)
        case row(UUID, section: String)
    }

    /// The table's rows as AppKit's diffable data source keeps them.
    private var source: ItemTableSource?
    /// The table in its scroll view, which `update(_:)` fills.
    let scrollView = NSScrollView()

    /// Makes the table and its scroll view, with a data source that asks this for each row's cell
    /// and its drags and drops.
    override init() {
        super.init()
        let table = ItemTableView()
        table.headerView = nil
        table.allowsEmptySelection = true
        table.allowsTypeSelect = false
        table.selectionHighlightStyle = .regular
        let column = NSTableColumn(identifier: Self.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.registerForDraggedTypes([Self.dragType, .fileURL, .png, .tiff, .pdf] + Self.dataTypes)
        table.setDraggingSourceOperationMask([.move, .link], forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        let source = ItemTableSource(tableView: table) { [weak self] table, _, row, entry in
            self?.cell(for: entry, in: table) ?? NSView()
        }
        source.defaultRowAnimation = .effectFade
        source.coordinator = self
        source.rowViewProvider = { [weak self] table, row, item in
            guard let self else { return NSTableRowView() }
            let identifier = ItemRowView.identifier
            let view = table.makeView(withIdentifier: identifier, owner: nil) as? ItemRowView ?? ItemRowView()
            view.identifier = identifier
            if case .header = item as? Entry { view.isHeading = true } else { view.isHeading = false }
            view.isTile = self.list?.tiles ?? false
            return view
        }
        self.source = source
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        table.menu = menu
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.horizontalScrollElasticity = .none
        self.table = table
    }

    /// Draws the table as `list` asks, for the first list it shows.
    private func configure(for list: ItemTableList) {
        guard let table else { return }
        table.style = list.isPage ? .inset : .plain
        table.allowsMultipleSelection = true
        table.takesKeyboard = list.takesKeyboard
        table.intercellSpacing = NSSize(width: list.sideRoom * 2, height: 0)
        if list.tiles { table.draggingDestinationFeedbackStyle = .gap }
        if list.tiles || list.isPage { table.backgroundColor = .clear }
    }

    weak var table: ItemTableView?
    private var list: ItemTableList?
    private var entries: [Entry] = []
    /// Each entry's part, and its row in that part.
    private var places: [(section: Int, row: Int?)] = []
    private var index: [Entry: Int] = [:]
    /// Each entry's height at `measuredWidth`, as its content last said or was measured.
    private var heights: [Entry: CGFloat] = [:]
    /// What each tile showed when its height was worked out.
    private var tileValues: [Entry: RowValue] = [:]
    private var measuredWidth: CGFloat = 0
    /// Cells that measure rows that have no cell on screen.
    private let sizers = (item: ItemRowCell(), event: EventRowCell(), day: DayLineCell(), header: HeaderCell())
    /// Entries whose height has changed since the table was last told.
    private var changed: Set<Entry> = []
    private var isMatching = false

    var model: AppModel? { list?.model }
    var actions: ItemTableActions { list?.actions ?? ItemTableActions() }
    var selection: Set<UUID> { list?.selection ?? [] }

    /// The latest list while the table holds its changes, applied once it doesn't.
    private var held: ItemTableList?
    /// The last request for the keyboard, once the table has been given its first list.
    private var keyboardRequest: Int?

    /// Shows `list`, or holds it while the table holds its changes.
    func update(_ list: ItemTableList) {
        if self.list == nil, held == nil { configure(for: list) }
        if let table, let asked = keyboardRequest, asked != list.keyboardRequest {
            DispatchQueue.main.async { [weak table] in
                guard let table, let window = table.window, window.firstResponder !== table else { return }
                window.makeFirstResponder(table)
            }
        }
        keyboardRequest = list.keyboardRequest
        if let table, table.isHolding, !entries.isEmpty {
            held = list
            return
        }
        held = nil
        self.list = list
        guard let table else { return }
        var entries: [Entry] = []
        var places: [(section: Int, row: Int?)] = []
        for (number, section) in list.sections.enumerated() {
            if section.header != nil {
                entries.append(.header(section.id))
                places.append((number, nil))
            }
            for (position, entry) in section.entries.enumerated() {
                entries.append(.row(entry.id, section: section.id))
                places.append((number, position))
            }
        }
        let old = self.entries
        self.entries = entries
        self.places = places
        index = Dictionary(entries.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        if old.isEmpty, !entries.isEmpty {
            table.sizeLastColumnToFit()
        }
        if old != entries {
            apply(from: old, to: table)
            // A heading that's become the first, or stopped being it, has a new height.
            let firsts = Set([old.first, entries.first].compactMap(\.self)).filter { if case .header = $0 { true } else { false } }
            if old.first != entries.first, !firsts.isEmpty {
                for entry in firsts { heights[entry] = nil }
                table.noteHeightOfRows(withIndexesChanged: IndexSet(firsts.compactMap { index[$0] }))
            }
        }
        refreshVisibleCells()
        noteChangedTileHeights()
        match(list.selection)
        table.actions = list.actions
        reportHeight()
    }

    /// Applies the list held while the table held its changes, or else gives the rows on
    /// screen what they show now, for those that held theirs.
    func catchUp() {
        guard let table, !table.isHolding else { return }
        if let held {
            update(held)
        } else {
            refreshVisibleCells()
        }
    }

    private var reportedHeight: CGFloat?

    /// Tells the list how tall its rows are, when it asks and that's changed.
    private func reportHeight() {
        guard let table, let fitsRows = list?.fitsRows else { return }
        let height = table.numberOfRows > 0 ? table.rect(ofRow: table.numberOfRows - 1).maxY : 0
        guard height != reportedHeight else { return }
        reportedHeight = height
        DispatchQueue.main.async { fitsRows(height) }
    }

    /// Gives the table its entries: once it has been drawn, rows that are gone fade out, rows
    /// that moved slide to their new place, and new rows fade in, as AppKit's diffable data
    /// source works them out; before, they're simply there. The selection the table drops as it
    /// goes isn't taken as a choice; `match` sets it again afterwards.
    private func apply(from old: [Entry], to table: NSTableView) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, Entry>()
        snapshot.appendSections([0])
        snapshot.appendItems(entries, toSection: 0)
        isMatching = true
        defer { isMatching = false }
        let animates = !old.isEmpty && (table as? ItemTableView)?.hasDrawn == true
        source?.apply(snapshot, animatingDifferences: animates)
    }

    /// Gives each row on screen its content again, with what it shows now, and measures
    /// again the rows that drew anything new.
    private func refreshVisibleCells() {
        guard let table else { return }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        for number in visible.location..<min(visible.location + visible.length, entries.count) {
            if let cell = table.view(atColumn: 0, row: number, makeIfNecessary: false) as? TableRowCell, configure(cell, for: entries[number]) {
                report(cell.place(width: cell.bounds.width > 0 ? cell.bounds.width : cellWidth), from: cell, for: entries[number])
            }
        }
    }

    /// Selects the rows of `selection`'s items.
    private func match(_ selection: Set<UUID>) {
        guard let table else { return }
        let rows = IndexSet(rows(of: selection))
        guard rows != table.selectedRowIndexes else { return }
        isMatching = true
        table.selectRowIndexes(rows, byExtendingSelection: false)
        isMatching = false
    }

    /// The table rows that show the items with `ids`, in order.
    func rows(of ids: Set<UUID>) -> [Int] {
        entries.indices.filter { if case .row(let id, _) = entries[$0] { ids.contains(id) } else { false } }
    }

    // MARK: Content

    private func section(at number: Int) -> ItemTableSection? {
        guard let list, places.indices.contains(number) else { return nil }
        return list.sections[places[number].section]
    }

    /// Which of `item`'s details its row at `number` shows: its part's, or the list's, in a list
    /// that fills its page.
    private func budget(for item: Item, at number: Int) -> RowBudget? {
        guard let list, list.isPage else { return nil }
        return section(at: number)?.budget ?? list.budgets?.budget(for: item)
    }

    private func entry(at number: Int) -> ItemTableEntry? {
        guard let section = section(at: number), let position = places[number].row else { return nil }
        return section.entries[position]
    }

    private func listRow(at number: Int) -> ListRow? {
        entry(at: number)?.listRow
    }

    /// The cell for `entry`, made or reused from the table's, showing it.
    private func cell(for entry: Entry, in table: NSTableView) -> TableRowCell {
        let identifier: NSUserInterfaceItemIdentifier
        switch row(for: entry) {
        case .none: identifier = HeaderCell.identifier
        case .item: identifier = ItemRowCell.identifier
        case .event: identifier = EventRowCell.identifier
        case .dayLine: identifier = DayLineCell.identifier
        }
        let cell: TableRowCell =
            table.makeView(withIdentifier: identifier, owner: nil) as? TableRowCell
            ?? {
                switch identifier {
                case ItemRowCell.identifier: ItemRowCell()
                case EventRowCell.identifier: EventRowCell()
                case DayLineCell.identifier: DayLineCell()
                default: HeaderCell()
                }
            }()
        configure(cell, for: entry)
        return cell
    }

    /// What `entry` shows, or nil for a heading.
    private func row(for entry: Entry) -> ItemTableRow? {
        guard case .row = entry, let number = index[entry] else { return nil }
        return self.entry(at: number)?.row
    }

    /// Gives `cell` what `entry` shows, and has it say when that changes height; returns
    /// whether the cell drew anything new.
    @discardableResult private func configure(_ cell: TableRowCell, for entry: Entry) -> Bool {
        guard let number = index[entry] else { return false }
        let drew = show(entry, number: number, in: cell)
        cell.onChange = { [weak self, weak cell] in
            guard let self, let cell else { return }
            report(cell.place(width: cell.bounds.width > 0 ? cell.bounds.width : cellWidth), from: cell, for: entry)
        }
        return drew
    }

    /// Shows `entry` in `cell`, and returns whether that drew anything new.
    @discardableResult private func show(_ entry: Entry, number: Int, in cell: TableRowCell) -> Bool {
        switch (entry, cell) {
        case (.header, let cell as HeaderCell):
            cell.show(section(at: number)?.header ?? ItemTableHeader(""), isFirst: number == 0)
        case (.row, _):
            switch (self.entry(at: number)?.row, cell) {
            case (.item(let content), let cell as ItemRowCell):
                cell.wrapsTitle = list?.wrapsTitles ?? false
                cell.isTile = list?.tiles ?? false
                cell.budget = budget(for: content.item, at: number)
                if let model { return cell.show(content, value: list?.values[content.item.id], model: model) }
            case (.event(let event, let line), let cell as EventRowCell):
                cell.show(event, line: line)
            case (.dayLine(let name), let cell as DayLineCell):
                cell.show(name)
            default: break
            }
        default: break
        }
        return true
    }

    /// Where an item's row's content starts and ends, in the window's coordinates, as the table
    /// lays out its first item's row.
    var rowEdges: ClosedRange<CGFloat>? {
        let row = entries.firstIndex { if case .row = $0 { true } else { false } }
        return table?.contentEdges(row: row.flatMap { $0 < (table?.numberOfRows ?? 0) ? $0 : nil })
    }

    /// How much narrower an item's cell is than the table's column, as the table lays out its
    /// first item's row.
    private var cellInset: CGFloat {
        guard let table else { return 0 }
        guard let row = entries.firstIndex(where: { if case .row = $0 { true } else { false } }), row < table.numberOfRows
        else { return 2 * table.cellRoom }
        return max(table.rect(ofColumn: 0).width - table.frameOfCell(atColumn: 0, row: row).width, 0)
    }

    /// The width of a cell, from the table's column.
    private var cellWidth: CGFloat {
        guard let table else { return 0 }
        return table.rect(ofColumn: 0).width - cellInset
    }

    /// Takes the height `entry`'s content says it needs, laid out in `cell`, and tells the
    /// table once the current pass of changes is done. An item's row takes its form's height in
    /// place of the one measured, and tells the table only when its form has changed it. A cell
    /// not yet at the width the table gives its row measured itself for another width, so it
    /// isn't taken: it's laid out again at that width, and says so then.
    private func report(_ height: CGFloat, from cell: NSView, for entry: Entry) {
        if let form = formHeight(entry) {
            guard let table, let number = index[entry], number < table.numberOfRows,
                abs(table.rect(ofRow: number).height - form) > 0.5
            else { return }
            let wasWaiting = !changed.isEmpty
            changed.insert(entry)
            if !wasWaiting { DispatchQueue.main.async { [weak self] in self?.noteChangedHeights() } }
            return
        }
        guard let table, let number = index[entry], number < table.numberOfRows,
            abs(cell.frame.width - table.frameOfCell(atColumn: 0, row: number).width) <= 0.5
        else { return }
        let width = table.rect(ofColumn: 0).width
        if width != measuredWidth {
            forgetHeights(at: width)
        }
        let wasWaiting = !changed.isEmpty
        if let height = Self.usable(height), abs((heights[entry] ?? 0) - height) > 0.5 {
            heights[entry] = height
            changed.insert(entry)
        }
        if !wasWaiting, !changed.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.noteChangedHeights() }
        }
    }

    private func noteChangedHeights() {
        guard let table else { return }
        let rows = IndexSet(changed.compactMap { index[$0] })
        changed = []
        guard !rows.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: rows)
        }
        reportHeight()
    }

    /// Forgets the heights measured at another width.
    private func forgetHeights(at width: CGFloat) {
        measuredWidth = width
        heights = [:]
        tileValues = [:]
    }

    /// The height of `entry`'s row by its form, from what it shows rather than measured; nil when
    /// it isn't an item's row in a list.
    private func formHeight(_ entry: Entry) -> CGFloat? {
        guard list?.tiles != true, case .item(let content) = row(for: entry), let model else { return nil }
        let budget = index[entry].flatMap { budget(for: content.item, at: $0) }
        let value = (list?.values[content.item.id] ?? ItemRowCell.value(of: content, model: model)).onRow(budget)
        return ItemRowCell.form(of: content, showing: value).layout(nested: content.depth > 0).height
    }

    /// The height of `entry`'s tile at `width`, worked out from what it shows rather than
    /// measured, and kept while it shows the same; nil when it isn't a tile with what it shows
    /// given.
    private func tileHeight(_ entry: Entry, width: CGFloat) -> CGFloat? {
        guard list?.tiles == true, case .item(let content) = row(for: entry), let value = list?.values[content.item.id] else { return nil }
        if let height = heights[entry], tileValues[entry] == value { return height }
        let height = ItemRowCell.tileHeight(value, showsUndo: model?.hold?.task == content.item.id, width: width)
        heights[entry] = height
        tileValues[entry] = value
        return height
    }

    /// Tells the table of the tiles whose height has changed with what they show, on screen
    /// or not.
    private func noteChangedTileHeights() {
        guard let table, list?.tiles == true, measuredWidth > 0 else { return }
        let width = cellWidth
        guard width > 0 else { return }
        var rows = IndexSet()
        for (number, entry) in entries.enumerated() {
            guard let before = heights[entry], let after = tileHeight(entry, width: width) else { continue }
            if abs(after - before) > 0.5 { rows.insert(number) }
        }
        guard !rows.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: rows)
        }
        reportHeight()
    }

    /// A row's height rounded up, or nil when it isn't one a row can have.
    private static func usable(_ height: CGFloat) -> CGFloat? {
        guard height.isFinite, height > 0, height < 10_000 else { return nil }
        return ceil(height)
    }

    /// The entry's height at `width`, measured with a cell of its kind.
    private func measure(_ entry: Entry, width: CGFloat) -> CGFloat {
        let sizer: TableRowCell =
            switch row(for: entry) {
            case .none: sizers.header
            case .item: sizers.item
            case .event: sizers.event
            case .dayLine: sizers.day
            }
        guard let number = index[entry] else { return RowStyle.rowHeight }
        show(entry, number: number, in: sizer)
        return Self.usable(sizer.place(width: width)) ?? RowStyle.rowHeight
    }

    // MARK: Rows

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard entries.indices.contains(row) else { return RowStyle.rowHeight }
        // An item's row is its form's height, whatever the width.
        if let height = formHeight(entries[row]) { return height }
        // A table not laid out yet has no width to measure its other rows at: its column's first
        // width is a placeholder. It measures them once its column has its width.
        guard (tableView.enclosingScrollView?.contentSize.width ?? 0) > 0 else {
            // A heading's lines don't wrap, so its height is the same at any width.
            if case .header = entries[row] { return measure(entries[row], width: Spacing.minimumListWidth) }
            return list?.tiles == true ? ItemRowCell.leastTileHeight : RowStyle.rowHeight
        }
        let entry = entries[row]
        let width = tableView.rect(ofColumn: 0).width
        if width != measuredWidth, !tableView.inLiveResize {
            forgetHeights(at: width)
        }
        let cellWidth = width - cellInset
        if cellWidth > 0, let height = tileHeight(entry, width: cellWidth) { return height }
        if let height = heights[entry] { return height }
        guard cellWidth > 0 else { return RowStyle.rowHeight }
        let height = measure(entry, width: cellWidth)
        heights[entry] = height
        return height
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard entries.indices.contains(row), case .row = entries[row] else { return false }
        if case .dayLine = self.row(for: entries[row]) { return false }
        return true
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isMatching, let table, let list else { return }
        let chosen = Set(table.selectedRowIndexes.compactMap { entry(at: $0)?.id })
        guard chosen != list.selection else { return }
        self.list?.selection = chosen
        list.select(chosen)
    }

    /// Measures every row again at the column's new width, without animating, once AppKit has
    /// finished resizing the column and laying out its cells at it.
    func tableViewColumnDidResize(_ notification: Notification) {
        guard let table, !table.inLiveResize else { return }
        DispatchQueue.main.async { [weak self, weak table] in
            guard let self, let table, !table.inLiveResize else { return }
            forgetHeights(at: table.rect(ofColumn: 0).width)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<entries.count))
            }
        }
    }

    /// Fills the table's menu for the row clicked: the selected rows when it's one of them,
    /// or else that row alone. A heading has none. The table's window becomes the one the menu's
    /// commands act in.
    func menuNeedsUpdate(_ menu: NSMenu) {
        table?.window?.makeKey()
        guard let table, table.clickedRow >= 0, let id = entry(at: table.clickedRow)?.id else {
            menu.removeAllItems()
            return
        }
        RowMenuItem.fill(menu, with: actions.menu(selection.contains(id) ? selection : [id]))
    }

    @objc func doubleClicked() {
        guard let table, table.clickedRow >= 0, let entry = entry(at: table.clickedRow) else { return }
        actions.open([entry.id])
    }

    // MARK: Drags

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggedRows = []
        if let table = tableView as? ItemTableView, table.isDraggingTiles {
            table.isDraggingTiles = false
            DispatchQueue.main.async { [weak self] in self?.catchUpAfterDrag() }
        }
    }

    /// Gives the table the rows it held while its tiles were dragged, and has it ask every row's
    /// height again.
    private func catchUpAfterDrag() {
        guard let table else { return }
        catchUp()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
        }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard list?.drags == true, let listRow = listRow(at: row), let data = try? JSONEncoder().encode(ItemsDrag(ids: [listRow.id])) else {
            return nil
        }
        let item = NSPasteboardItem()
        item.setData(data, forType: Self.dragType)
        return item
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
        forRowIndexes rowIndexes: IndexSet
    ) {
        guard let first = rowIndexes.first, let row = listRow(at: first) else { return }
        // An item in several parts has a selected row in each, and all of them are dragged; the
        // drag comes from the part of the row under the pointer.
        let under = tableView.window.map { tableView.row(at: tableView.convert($0.convertPoint(fromScreen: screenPoint), from: nil)) }
        let grabbed = under.flatMap { rowIndexes.contains($0) ? $0 : nil } ?? first
        _ = model?.dragged(row.item, from: section(at: grabbed)?.dropGroup)
        draggedRows = rowIndexes
        if list?.tiles == true { (tableView as? ItemTableView)?.isDraggingTiles = true }
        let count = rowIndexes.count { listRow(at: $0) != nil }
        let pictured = list?.tiles == true ? Self.picture(of: first, in: tableView) : nil
        if list?.tiles == true, count == 1, let pictured, pictured.frame.width > 0, pictured.frame.height > 0 {
            session.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, index, _ in
                if index == 0 {
                    item.setDraggingFrame(pictured.frame, contents: pictured.picture)
                } else {
                    item.imageComponentsProvider = { [] }
                }
            }
            return
        }
        let chip = DragChip.image(title: count > 1 ? "\(count) items" : row.item.displayTitle, appearance: tableView.effectiveAppearance)
        guard let window = tableView.window else { return }
        let point = tableView.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let frame = NSRect(x: point.x - 14, y: point.y - chip.size.height / 2, width: chip.size.width, height: chip.size.height)
        session.draggingFormation = .none
        session.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, index, _ in
            if index == 0 {
                item.setDraggingFrame(frame, contents: chip)
            } else {
                item.imageComponentsProvider = { [] }
            }
        }
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        dropTarget = (row, proposedDropOperation)
        let operation = validate(tableView, info, row: row, proposedDropOperation: proposedDropOperation)
        if list?.tiles == true, isItemsDrag(info), let table = tableView as? ItemTableView {
            let slot = slotHeight(for: info, in: tableView)
            if tableView.rowHeight != slot { tableView.rowHeight = slot }
            if !operation.isEmpty, dropTarget.operation == .above || dropTarget.row < 0 {
                let gap = slot * CGFloat(max(info.numberOfValidItemsForDrop, 1))
                table.showDropOutline(
                    in: NSRect(x: 0, y: top(of: max(dropTarget.row, 0), in: tableView), width: tableView.bounds.width, height: gap))
            } else {
                table.hideDropOutline()
            }
        }
        return operation
    }

    /// The drop a validation settled on.
    private var dropTarget: (row: Int, operation: NSTableView.DropOperation) = (-1, .on)
    /// The rows a drag from this table takes out of it, which the table closes up while it's
    /// dragged.
    private var draggedRows = IndexSet()

    /// How tall a tile dragged in is: the gap the table opens between two tiles for it is one
    /// row of the table's `rowHeight` for each item dropped.
    private func slotHeight(for info: NSDraggingInfo, in tableView: NSTableView) -> CGFloat {
        var height: CGFloat = 0
        info.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, _, stop in
            height = item.draggingFrame.height
            stop.pointee = true
        }
        return max(height, ItemRowCell.leastTileHeight)
    }

    /// Where table row `row` starts, with no gap open and the rows dragged from it closed up.
    private func top(of row: Int, in tableView: NSTableView) -> CGFloat {
        (0..<min(row, tableView.numberOfRows)).reduce(0) { top, index in
            draggedRows.contains(index) ? top : top + self.tableView(tableView, heightOfRow: index) + tableView.intercellSpacing.height
        }
    }

    private func retarget(_ tableView: NSTableView, _ row: Int, _ operation: NSTableView.DropOperation) {
        dropTarget = (row, operation)
        tableView.setDropRow(row, dropOperation: operation)
    }

    private func validate(
        _ tableView: NSTableView, _ info: NSDraggingInfo, row: Int, proposedDropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard let model, let list else { return [] }
        if !isItemsDrag(info) {
            let under = tableView.row(at: tableView.convert(info.draggingLocation, from: nil))
            guard let target = listRow(at: under)?.item, !target.isTrashed, !providers(in: info).isEmpty else { return [] }
            retarget(tableView, under, .on)
            return .copy
        }
        guard list.drags else { return [] }
        let onto = proposedDropOperation == .on ? listRow(at: row)?.item : nil
        if let takes = list.takesRows, isFromElsewhere(model.drag.ids) {
            if let onto, let operation = operation(onto: onto, model) { return operation }
            if onto != nil, list.tiles { return [] }
            guard takes.can(model.drag.ids) else { return [] }
            guard let place = place(above: row) else {
                retarget(tableView, -1, .on)
                return .move
            }
            let section = list.sections[place.section]
            guard section.dropsBetween else { return [] }
            retarget(tableView, row, .above)
            return .move
        }
        if list.reorder != nil {
            guard place(above: row) != nil else { return [] }
            retarget(tableView, row, .above)
            return list.raisesRows && isFromElsewhere(model.drag.ids) ? .link : .move
        }
        if let onto, let operation = operation(onto: onto, model) { return operation }
        if proposedDropOperation == .on, let event = event(at: row), !event.seriesID.isEmpty {
            return .link
        }
        if onto != nil, list.tiles { return [] }
        guard let place = place(above: row), list.sections[place.section].dropsBetween else { return [] }
        retarget(tableView, row, .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let model, let list else { return false }
        if !isItemsDrag(info) {
            guard let target = listRow(at: row)?.item else { return false }
            let providers = providers(in: info)
            guard !providers.isEmpty else { return false }
            model.attach(providers, to: target)
            return true
        }
        guard list.drags else { return false }
        let drags = drags(in: info)
        if let takes = list.takesRows, isFromElsewhere(drags.flatMap(\.ids)) {
            if dropOperation == .on, let target = listRow(at: row)?.item { return model.drop(drags, onRowOf: target) }
            guard row >= 0, let place = place(above: row) else { return takes.take(drags, 0, [], [], nil) }
            let section = list.sections[place.section]
            return takes.take(drags, place.row, section.rows, list.sections.map(\.rows), section.dropGroup)
        }
        if let reorder = list.reorder {
            guard let place = place(above: row) else { return false }
            reorder(drags, place.row, list.sections[place.section].rows)
            return true
        }
        if dropOperation == .on, let target = listRow(at: row)?.item {
            return model.drop(drags, onRowOf: target)
        }
        if dropOperation == .on, let event = event(at: row) {
            return model.drop(drags, on: event)
        }
        guard let place = place(above: row) else { return false }
        let section = list.sections[place.section]
        model.drop(drags, at: place.row, in: section.rows, project: list.project, into: section.dropGroup)
        return true
    }

    /// What the rows being dragged do dropped on `target`'s row: they're raised at a meeting,
    /// and put under anything else. Nil when they can't be.
    private func operation(onto target: Item, _ model: AppModel) -> NSDragOperation? {
        if target.isMeeting { return model.canRaiseDragging(at: target) ? .link : nil }
        return model.canDrop(onto: target, before: nil) ? .move : nil
    }

    /// The part, and the row in it, that a drop on the line above table row `row` goes before;
    /// past the end of a part when `row` is the next part's heading or after the last row.
    private func place(above row: Int) -> (section: Int, row: Int)? {
        guard let list, !list.sections.isEmpty else { return nil }
        if row >= entries.count {
            let last = list.sections.count - 1
            return (last, list.sections[last].rows.count)
        }
        let place = places[row]
        if let position = place.row {
            return (place.section, list.sections[place.section].entries[..<position].count { $0.listRow != nil })
        }
        guard place.section > 0 else { return (0, 0) }
        return (place.section - 1, list.sections[place.section - 1].rows.count)
    }

    /// The calendar event of table row `row`, if it's an event's.
    private func event(at row: Int) -> CalendarEvent? {
        guard let entry = entry(at: row), case .event(let event, _) = entry.row else { return nil }
        return event
    }

    /// A picture of table row `row` as it's drawn, and where it is, for dragging a tile as
    /// itself; nil when the row has no size to draw. The table hides a row it drags, so the row
    /// is shown while it's drawn.
    private static func picture(of row: Int, in tableView: NSTableView) -> (picture: NSImage, frame: NSRect)? {
        guard let view = tableView.rowView(atRow: row, makeIfNecessary: false), view.bounds.width > 0, view.bounds.height > 0,
            let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return nil }
        let isHidden = view.isHidden
        view.isHidden = false
        view.cacheDisplay(in: view.bounds, to: picture)
        view.isHidden = isHidden
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(picture)
        return (image, view.frame)
    }

    private func isItemsDrag(_ info: NSDraggingInfo) -> Bool {
        info.draggingPasteboard.types?.contains(Self.dragType) ?? false
    }

    /// Whether rows with `ids` are dragged in from another list: none of them is one of this
    /// table's.
    private func isFromElsewhere(_ ids: [UUID]) -> Bool {
        guard !ids.isEmpty else { return false }
        let own = Set(entries.compactMap { if case .row(let id, _) = $0 { id } else { nil } })
        return own.isDisjoint(with: ids)
    }

    private func drags(in info: NSDraggingInfo) -> [ItemsDrag] {
        ItemsDrag.read(from: info.draggingPasteboard)
    }

    /// What's dragged in from elsewhere that can be added as files: files, and pictures
    /// and PDFs.
    private func providers(in info: NSDraggingInfo) -> [NSItemProvider] {
        let pasteboard = info.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls.compactMap { NSItemProvider(contentsOf: $0) }
        }
        return (pasteboard.pasteboardItems ?? []).compactMap { item in
            for type in AppModel.droppedFileTypes where type != .fileURL {
                let pasteboardType = NSPasteboard.PasteboardType(type.identifier)
                if let data = item.data(forType: pasteboardType) {
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(for: type) { load in
                        load(data, nil)
                        return nil
                    }
                    return provider
                }
            }
            return nil
        }
    }
}
