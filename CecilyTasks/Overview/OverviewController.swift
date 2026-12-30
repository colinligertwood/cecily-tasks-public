import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The Overview, the day's board: today's work in columns of tiles by how far along it is: the
/// Inbox; Tasks, what could be done today or later; Today, what's due or scheduled today or before;
/// Waiting; and Done Today. Each item is a tile of its own in one column, the furthest along of
/// those it's in (`Overview`), a subtask naming its task in its tags, in one stack in the order
/// they're put in. A tile dragged to another column moves there at once, with whatever that
/// takes (`MoveSteps`), to where it's dropped, as the tiles there part to show where; one
/// dropped onto a tile goes under it. One a command moves to another column holds its place
/// while it's selected. The columns share the board's width, from its leading edge, a line after
/// each, between `leastColumnWidth` and `mostColumnWidth`: once they don't fit at the least, the
/// one that matters least to the day folds to a strip in its place and the rest share the room
/// again (`BoardColumnPlace.fitting`), opening again once there's room. The chevron in a column's
/// heading folds it to a narrow strip with its symbol, count and name, which still takes tiles
/// dropped on it, and the open columns share what's left; which are folded that way is kept on the
/// device. Clicking a strip opens its column, folding another for room when it needs to.
/// ← and → move to the next open column. Each column is an item table drawing its rows as tiles.
final class OverviewController: NSViewController, RowEditor {
    /// The narrowest a column can be, its tiles 16 points narrower.
    static let leastColumnWidth: CGFloat = 173
    /// The widest a column can be.
    static let mostColumnWidth: CGFloat = 280
    /// The room on each side of a row's content in a column: the room around a tile, then 12
    /// inside it, as at its top and bottom.
    static let margin = ItemRowView.tileInset.width + Spacing.medium
    /// How wide a folded column is.
    static let foldedWidth: CGFloat = 36
    /// Where the ids of the folded columns are kept, apart by spaces.
    static let foldedKey = "folded-board-columns"

    let model: AppModel
    private let feed = ListFeed(BoardRows())
    private let places = BoardPlaces()
    private let board = BoardView()
    private let stack = NSStackView()
    private let emptyScreen = EmptyPageView()
    private var columns: [BoardColumnPlace: BoardColumnView] = [:]
    /// Each column's request for the keyboard, raised when ← or → moves to it.
    private var keyboardRequests: [BoardColumnPlace: Int] = [:]
    /// The column whose strip was clicked open, kept open before the others while some are folded
    /// for room.
    private var opened: BoardColumnPlace?
    /// The columns folded for room when the board was last drawn; nil until it's been drawn at its
    /// width.
    private var foldedForRoom: Set<BoardColumnPlace>?
    /// The open columns' rows' selection IDs, in order, as last drawn.
    private var shownOrder: [(place: BoardColumnPlace, ids: [UUID])] = []
    private var rowIDs: [UUID]?
    private var subtitle = ""

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// Which of `columns` are open in `width`, those that matter most, `first` before them, and
    /// which of those not `folded` already fold for room, and how wide each open one is.
    static func fitting(_ columns: [BoardColumnPlace], folded: Set<BoardColumnPlace>, first: BoardColumnPlace? = nil, in width: CGFloat) -> (
        columns: [BoardColumnPlace], folded: Set<BoardColumnPlace>, width: CGFloat
    ) {
        BoardColumnPlace.fitting(
            columns, folded: folded, first: first, in: width, least: leastColumnWidth, most: mostColumnWidth, strip: foldedWidth)
    }

    override func loadView() {
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.alignment = .top
        stack.spacing = 0
        board.content(stack, empty: emptyScreen, headingHeight: BoardHeaderView.height)
        board.widthChanged = { [weak self] width in
            guard let self, width != places.width else { return }
            places.width = width
            render()
        }
        for place in BoardColumnPlace.allCases {
            let column = BoardColumnView(place: place)
            column.fold = { [weak self] in self?.setFolded(place, true) }
            column.open = { [weak self] in self?.setFolded(place, false) }
            column.newItem = { [weak self] in self?.model.newItem(inColumn: place.column) }
            column.todayLimit = { [weak self] in self?.model.todayLimit ?? 0 }
            column.setTodayLimit = { [weak self] in self?.model.todayLimit = $0 }
            column.dropOnStrip = { [weak self] drags in self?.dropOnStrip(drags, at: place) ?? false }
            column.canDropOnStrip = { [weak self] ids in self?.model.canDrop(ids, on: place.column) ?? false }
            columns[place] = column
            stack.addArrangedSubview(column)
            column.heightAnchor.constraint(equalTo: stack.heightAnchor).isActive = true
        }
        view = board
        let model = model
        let places = places
        feed.start(model: model, filter: BoardRows.filter, shown: \.shown) { BoardRows($0, model: $1, places: places) }
        render()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        feed.show(in: view.window)
        view.window?.subtitle = subtitle
        model.mainWindow.boardMoves = boardMoves()
        model.mainWindow.rowEditor = self
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        if model.mainWindow.boardMoves != nil { model.mainWindow.boardMoves = nil }
    }

    /// The editor opens in the first column that has one of `items`.
    func edit(_ request: DetailRequest, of items: [Item]) {
        let ids = Set(items.map(\.id))
        guard let place = shownOrder.first(where: { !ids.isDisjoint(with: $0.ids) })?.place else { return }
        columns[place]?.table.edit(request, of: items)
    }

    // MARK: Drawing

    /// What the board shows of the store and the model, worked out where it's watched.
    private struct Shown {
        let rows: BoardRows
        let values: [UUID: RowValue]
        let isLoaded: Bool
        let selection: Set<UUID>
        let todayLimit: Int
        let subtitle: String
        let today: LocalDate
    }

    /// Draws the board as the store and the model have it, and again whenever what it read changes.
    private func render() {
        let model = model
        let feed = feed
        let shown = withObservationTracking {
            Shown(
                rows: feed.rows, values: feed.values, isLoaded: feed.isLoaded, selection: model.selection, todayLimit: model.todayLimit,
                subtitle: model.listSubtitle(), today: model.today)
        } onChange: { [weak self] in
            Task { @MainActor in self?.render() }
        }
        draw(shown)
    }

    private func draw(_ shown: Shown) {
        let folded = Self.folded()
        places.folded = folded
        var fitting = Self.fitting(BoardColumnPlace.allCases, folded: folded, first: opened, in: places.width)
        let nowForRoom = fitting.folded
        if places.width > 0 {
            if let before = foldedForRoom {
                for place in nowForRoom.subtracting(before) { letGo(of: place, in: shown.rows) }
            }
            foldedForRoom = nowForRoom
        }
        if places.width > 0, nowForRoom.isEmpty, opened != nil {
            opened = nil
            fitting = Self.fitting(BoardColumnPlace.allCases, folded: folded, first: nil, in: places.width)
        }
        places.opened = opened
        var order: [(place: BoardColumnPlace, ids: [UUID])] = []
        for place in BoardColumnPlace.allCases {
            guard let column = columns[place] else { continue }
            let sections = Self.sections(of: place, in: shown.rows)
            let count = Set(sections.flatMap { $0.rows.map(\.id) }).count
            let limit = place == .items(.today) ? shown.todayLimit : 0
            let isOpen = fitting.columns.contains(place)
            column.show(isOpen: isOpen, count: count, limit: limit, width: (isOpen ? fitting.width : Self.foldedWidth) + 1)
            if isOpen {
                let ids = sections.flatMap(\.entries).map(\.id)
                order.append((place, ids))
                column.table.update(list(for: place, sections: sections, ids: ids, shown: shown))
            }
        }
        shownOrder = order
        let ids = order.flatMap(\.ids)
        if shown.isLoaded, ids.isEmpty {
            emptyScreen.show(EmptyPage(.overview, on: shown.today, symbol: Page.overview.symbol))
            emptyScreen.isHidden = false
        } else {
            emptyScreen.isHidden = true
        }
        let rows = shown.rows
        model.mainWindow.arrangeableRows = [rows.inbox, rows.actions, rows.today, rows.waiting, rows.done]
        model.mainWindow.reordersRows = true
        if let before = rowIDs, before != ids {
            let kept = model.keptSelection(before: before, now: ids)
            if kept != model.selection { model.selection = kept }
        }
        rowIDs = ids
        subtitle = shown.subtitle
        view.window?.subtitle = shown.subtitle
    }

    /// The table of `place`'s open column: its tiles, the board's selection, its own commands, and
    /// what a drop in it does.
    private func list(for place: BoardColumnPlace, sections: [ItemTableSection], ids: [UUID], shown: Shown) -> ItemTableList {
        let model = model
        let items = sections.flatMap { $0.rows.map(\.item) }
        let actions = ItemTableActions.forRows(
            items, order: ids, selection: Binding(get: { model.selection }, set: { model.selection = $0 }), model: model,
            listCommands: Self.tableMenu(for: place, model), movesTo: place != .items(.inbox),
            arrow: { [weak self] key, modifiers in self?.arrow(key, modifiers: modifiers, from: place) ?? false })
        return ItemTableList(
            model: model, sections: sections, values: shown.values, selection: shown.selection, select: { model.selection = $0 },
            actions: actions,
            takesRows: TableDrop(can: { model.canDrop($0, on: place.column) }) { [weak self] drags, index, rows, sections, group in
                self?.drop(drags, on: place.column, at: index, in: rows, of: sections, group: group) ?? false
            },
            tiles: true, margin: Self.margin, wrapsTitles: true, keyboardRequest: keyboardRequests[place] ?? 0)
    }

    /// The column's rows, in parts as its list has them.
    private static func sections(of place: BoardColumnPlace, in rows: BoardRows) -> [ItemTableSection] {
        switch place {
        case .items(.inbox):
            rows.inbox.isEmpty ? [] : [ItemTableSection(id: "inbox", rows: rows.inbox, content: rows.content)]
        case .items(.actions):
            rows.actions.isEmpty ? [] : [ItemTableSection(id: "actions", rows: rows.actions, content: rows.content)]
        case .items(.today):
            rows.today.isEmpty ? [] : [ItemTableSection(id: "today", rows: rows.today)]
        case .items(.waiting):
            rows.waiting.isEmpty ? [] : [ItemTableSection(id: "waiting", rows: rows.waiting, content: rows.content)]
        case .items(.doneToday):
            rows.done.isEmpty ? [] : [ItemTableSection(id: "done", rows: rows.done)]
        }
    }

    /// The column's own commands in a row's menu, as its list has them.
    private static func tableMenu(for place: BoardColumnPlace, _ model: AppModel) -> (([Item]) -> [RowMenuItem])? {
        switch place {
        case .items(.inbox): InboxPage.tableMenu(model)
        case .items(.waiting): WaitingPage.tableMenu(model)
        default: nil
        }
    }

    // MARK: Folding

    /// The columns folded to a strip, as kept on the device.
    private static func folded() -> Set<BoardColumnPlace> {
        let ids = Set((UserDefaults.standard.string(forKey: foldedKey) ?? "").split(separator: " ").map(String.init))
        return Set(BoardColumnPlace.allCases.filter { ids.contains($0.id) })
    }

    /// Folds `place` to a strip, letting go of its tiles that are selected, or opens it again,
    /// before the other columns when there isn't room for them all.
    private func setFolded(_ place: BoardColumnPlace, _ isFolded: Bool) {
        let kept = UserDefaults.standard.string(forKey: Self.foldedKey) ?? ""
        var ids = kept.split(separator: " ").map(String.init).filter { $0 != place.id }
        if isFolded {
            ids.append(place.id)
            letGo(of: place, in: feed.rows)
        } else {
            let stillFolded = Set(BoardColumnPlace.allCases.filter { ids.contains($0.id) })
            if Self.fitting(BoardColumnPlace.allCases, folded: stillFolded, first: opened, in: places.width).folded.contains(place) {
                opened = place
            }
        }
        UserDefaults.standard.set(ids.joined(separator: " "), forKey: Self.foldedKey)
        render()
    }

    /// Lets go of `place`'s tiles that are selected.
    private func letGo(of place: BoardColumnPlace, in rows: BoardRows) {
        let inColumn = Set(rows.rows(in: place.column).map(\.id))
        if !model.selection.isDisjoint(with: inColumn) { model.selection.subtract(inColumn) }
    }

    // MARK: Moving

    /// Moves tiles dropped on `place`'s strip into its column, at its top.
    private func dropOnStrip(_ drags: [ItemsDrag], at place: BoardColumnPlace) -> Bool {
        let rows = feed.rows.rows(in: place.column)
        guard model.canDrop(drags.flatMap(\.ids), on: place.column) else { return false }
        return drop(drags, on: place.column, at: 0, in: rows, of: [rows], group: nil)
    }

    /// Moves dragged rows into `column` at once, where they were dropped; the board shows them
    /// there as soon as they've moved, though they stay selected.
    private func drop(
        _ drags: [ItemsDrag], on column: OverviewColumn, at index: Int, in rows: [ListRow], of sections: [[ListRow]], group: DropGroup?
    ) -> Bool {
        for id in drags.flatMap(\.ids) { places.moving[id] = column }
        return model.drop(drags, into: column, at: index, in: rows, of: sections, group: group)
    }

    /// Moving the selected tiles to the column beside theirs, among those showing, when they're
    /// all in one column and the move rules can put them there: at its top, at once, still
    /// selected, the keyboard going with them.
    private func boardMoves() -> BoardMoves {
        let (model, places) = (model, places)
        let target = { (step: Int) -> (column: OverviewColumn, ids: [UUID])? in
            let ids = Array(model.selection)
            let from = Set(ids.compactMap { places.columns[$0] })
            guard !ids.isEmpty, from.count == 1, let column = from.first else { return nil }
            let shown = Self.fitting(BoardColumnPlace.allCases, folded: places.folded, first: places.opened, in: places.width).columns
                .map(\.column)
            guard let next = OverviewColumn.beside(column, step: step, among: shown), model.canDrop(ids, on: next) else { return nil }
            return (next, ids)
        }
        return BoardMoves(
            can: { target($0) != nil },
            move: { [weak self] step in
                guard let self, let (column, ids) = target(step) else { return false }
                let rows = feed.rows.rows(in: column)
                guard drop([ItemsDrag(ids: ids)], on: column, at: 0, in: rows, of: [rows], group: nil) else { return false }
                keyboardRequests[.items(column), default: 0] += 1
                render()
                return true
            })
    }

    /// ← or → moves to the next column while no item or event is open. False for any other key.
    private func arrow(_ key: KeyEquivalent, modifiers: EventModifiers, from place: BoardColumnPlace) -> Bool {
        guard model.openItem == nil, model.openEvent == nil else { return false }
        let modifiers = modifiers.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty, key == .leftArrow || key == .rightArrow else { return false }
        return step(from: place, key)
    }

    /// Moves the selection from `place` to the next column that has rows, to the left with ←
    /// and the right with →, at the same place in its list, and gives that column the keyboard.
    private func step(from place: BoardColumnPlace, _ key: KeyEquivalent) -> Bool {
        let columns = shownOrder
        guard let index = columns.firstIndex(where: { $0.place == place }) else { return false }
        let direction = key == .leftArrow ? -1 : 1
        var next = index + direction
        while columns.indices.contains(next), columns[next].ids.isEmpty { next += direction }
        guard columns.indices.contains(next) else { return false }
        let position = columns[index].ids.firstIndex { model.selection.contains($0) } ?? 0
        let target = columns[next].ids
        keyboardRequests[columns[next].place, default: 0] += 1
        model.selection = [target[min(position, target.count - 1)]]
        return true
    }
}

/// The board's view: the lane's grey, the headings' strip across its top with a line under it, the
/// columns side by side from its leading edge, and the empty screen over them. It says when its
/// width changes, for the board to fit its columns to it.
final class BoardView: NSView {
    var widthChanged: (CGFloat) -> Void = { _ in }
    private var reportedWidth: CGFloat = -1

    /// Lays out `stack`, the columns, and `empty` over them, under a strip `headingHeight` tall.
    func content(_ stack: NSStackView, empty: NSView, headingHeight: CGFloat) {
        let lane = NSBox()
        lane.boxType = .custom
        lane.borderWidth = 0
        lane.fillColor = ItemRowView.lane
        let strip = NSBox()
        strip.boxType = .custom
        strip.borderWidth = 0
        strip.fillColor = ItemRowView.card
        let line = NSBox()
        line.boxType = .separator
        for part in [lane, strip, line, stack, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        clipsToBounds = true
        let fits = stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor)
        fits.priority = .defaultHigh
        NSLayoutConstraint.activate([
            lane.topAnchor.constraint(equalTo: topAnchor), lane.bottomAnchor.constraint(equalTo: bottomAnchor),
            lane.leadingAnchor.constraint(equalTo: leadingAnchor), lane.trailingAnchor.constraint(equalTo: trailingAnchor),
            strip.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), strip.heightAnchor.constraint(equalToConstant: headingHeight),
            strip.leadingAnchor.constraint(equalTo: leadingAnchor), strip.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: strip.bottomAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), fits,
            empty.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), empty.bottomAnchor.constraint(equalTo: bottomAnchor),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor), empty.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        guard width != reportedWidth else { return }
        reportedWidth = width
        DispatchQueue.main.async { [weak self] in self?.widthChanged(width) }
    }
}
