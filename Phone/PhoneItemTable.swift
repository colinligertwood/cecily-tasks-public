import CecilyKit
import SwiftData
import SwiftUI
import TasksCore
import UIKit

/// A swipe's button on a row.
struct PhoneSwipe {
    let title: String
    let symbol: String
    var isDestructive = false
    let action: () -> Void
}

/// A row of the table: an item, or something else with its own text and, if it has one, an action.
/// `look` is anything else its row shows, such as a calendar's colour, to tell when it changes.
enum PhoneTableEntry {
    case item(ListRow)
    case other(id: String, title: NSAttributedString, details: NSAttributedString?, mark: PhoneRowMark? = nil, look: String = "", tap: (() -> Void)?)
    /// A day's name over its events, which can't be chosen. Once it's scrolled up under its part's
    /// heading, the heading's last line names the day instead.
    case day(LocalDate, title: NSAttributedString)

    var key: String {
        switch self {
        case .item(let row): "\(row.id)/\(row.depth)/\(row.isDimmed)"
        case .other(let id, _, _, _, _, _): id
        case .day(let day, _): "day/\(day)"
        }
    }

    /// What it shows, to tell when its row needs drawing again.
    func signature(today: LocalDate) -> String {
        switch self {
        case .item(let row):
            let tags = PhoneTags.glance(row.item, under: row.under, today: today).map(\.id).joined(separator: "|")
            return
                "\(row.item.displayTitle)/\(row.item.isDone)/\(row.item.takesDone)/\(row.item.isHidden(today: today))/\(row.item.isOverdue(.due, today: today))/\(row.item.isOverdue(.scheduled, today: today))/\(tags)"
        case .other(_, let title, let details, _, let look, _):
            return title.string + (details?.string ?? "") + look
        case .day(_, let title):
            return title.string
        }
    }
}

/// A part of the table, under a heading of its lines, with its `action` at the heading's end when
/// it has one. Its items' rows can be dragged when `drags`. `group` is the list's group they're in.
/// With `dropsBetween` off, nothing is dropped between them. `place` is where a task's arrow opens
/// its subtasks, the one its rows were made for.
struct PhoneTableSection {
    let id: String
    var place = ""
    var lines: [PhoneListPart.Line] = []
    var entries: [PhoneTableEntry]
    var group: DropGroup?
    var dropsBetween = true
    var drags = true
    var action: PhoneHeaderAction?

    var rows: [ListRow] {
        entries.compactMap { if case .item(let row) = $0 { row } else { nil } }
    }
}

/// A list's rows in a table. Tapping an item's row opens it. Swiping it to the right marks it done,
/// unless it's in the Trash, and swiping it to the left shows what every item's row has there
/// (`PhoneSwipe.standard`), which holding it shows in a menu too, with more it can do there.
/// Holding a row and moving it drags it. Dropped between rows, it goes there in the list's order,
/// so the list's other parts keep theirs, and it moves into another of the list's groups when
/// that's one rows can be moved into. Dropped on the middle of a row, it goes under it.
struct PhoneItemTable: View {
    let sections: [PhoneTableSection]
    let open: (UUID) -> Void
    @Environment(\.barClearance) private var clearance

    var body: some View {
        // The bar's safe area padding, around the tab's NavigationStack, doesn't reach the safe
        // area the page measures, so the table adds the bar's clearance itself.
        GeometryReader { space in
            let safe = space.safeAreaInsets
            ItemTable(sections: sections, open: open, margins: EdgeInsets(top: safe.top, leading: 0, bottom: safe.bottom + clearance, trailing: 0))
                .ignoresSafeArea()
        }
    }
}

/// The table, under everything around it, with `margins` at its edges to scroll clear of it.
private struct ItemTable: UIViewRepresentable {
    let sections: [PhoneTableSection]
    let open: (UUID) -> Void
    let margins: EdgeInsets
    @Environment(\.modelContext) private var store
    @Environment(TasksDay.self) private var day
    @Environment(PhoneUndo.self) private var undo
    @Environment(PhoneMoving.self) private var moving
    @Environment(PhoneRowSheets.self) private var rowSheets
    @Environment(PhoneViewChoices.self) private var choices

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: UIViewRepresentableContext<ItemTable>) -> UITableView {
        let table = UITableView(frame: .zero, style: .plain)
        table.register(PhoneRowCell.self, forCellReuseIdentifier: PhoneRowCell.identifier)
        table.register(PhoneHeaderView.self, forHeaderFooterViewReuseIdentifier: PhoneHeaderView.identifier)
        table.delegate = context.coordinator
        table.rowHeight = PhoneRowHeight.row
        table.separatorStyle = .none
        table.tableFooterView = UIView()
        table.estimatedRowHeight = 0
        table.estimatedSectionHeaderHeight = 0
        table.estimatedSectionFooterHeight = 0
        table.sectionHeaderTopPadding = 0
        table.insetsContentViewsToSafeArea = false
        table.contentInsetAdjustmentBehavior = .never
        table.dragDelegate = context.coordinator
        table.dropDelegate = context.coordinator
        table.dragInteractionEnabled = true
        context.coordinator.connect(table)
        return table
    }

    func updateUIView(_ table: UITableView, context: UIViewRepresentableContext<ItemTable>) {
        context.coordinator.update(self, store: store, day: day, undo: undo, moving: moving, rowSheets: rowSheets, choices: choices)
        let insets = UIEdgeInsets(top: margins.top, left: 0, bottom: margins.bottom, right: 0)
        guard table.contentInset != insets else { return }
        let isAtTop = table.contentOffset.y <= -table.contentInset.top
        table.contentInset = insets
        table.verticalScrollIndicatorInsets = insets
        if isAtTop { table.contentOffset.y = -insets.top }
    }

    final class Coordinator: NSObject, UITableViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate {
        private var table: ItemTable?
        private var store: ModelContext?
        private var day: TasksDay?
        private var undo: PhoneUndo?
        private var moving: PhoneMoving?
        private var rowSheets: PhoneRowSheets?
        private var choices: PhoneViewChoices?
        private weak var view: UITableView?
        private var sections: [PhoneTableSection] = []
        private var source: UITableViewDiffableDataSource<String, String>?
        private var dragging: (item: Item, from: IndexPath)?
        /// The row a drop would go into, shown highlighted: the table doesn't mark it itself.
        private var dropTarget: IndexPath?
        /// The row lifted to be dragged, which is dragging once its drag begins.
        private var lifted: (item: Item, from: IndexPath)?
        /// What each row showed when it was last drawn.
        private var signatures: [String: String] = [:]
        /// What each part's heading last showed: its lines, and its action's title.
        private var headings: [String: String] = [:]

        func connect(_ view: UITableView) {
            self.view = view
            source = UITableViewDiffableDataSource(tableView: view) { [weak self] view, path, _ in
                let cell = view.dequeueReusableCell(withIdentifier: PhoneRowCell.identifier, for: path)
                if let cell = cell as? PhoneRowCell { self?.configure(cell, at: path) }
                return cell
            }
            source?.defaultRowAnimation = .fade
            view.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { [weak self] (view: UITableView, _) in
                self?.textSizeChanged(in: view)
            }
        }

        /// Draws every row and heading again at the person's new text size, at the row height it
        /// gives.
        private func textSizeChanged(in view: UITableView) {
            guard let source else { return }
            view.rowHeight = PhoneRowHeight.row
            var snapshot = source.snapshot()
            snapshot.reloadSections(snapshot.sectionIdentifiers)
            source.apply(snapshot, animatingDifferences: false)
        }

        func update(
            _ table: ItemTable, store: ModelContext, day: TasksDay, undo: PhoneUndo, moving: PhoneMoving, rowSheets: PhoneRowSheets,
            choices: PhoneViewChoices
        ) {
            self.table = table
            self.rowSheets = rowSheets
            self.choices = choices
            self.store = store
            self.day = day
            self.undo = undo
            self.moving = moving
            guard dragging == nil else { return }
            sections = table.sections
            show(animated: dragging == nil && source?.snapshot().numberOfItems ?? 0 > 0)
        }

        private func show(animated: Bool) {
            guard let source else { return }
            var snapshot = NSDiffableDataSourceSnapshot<String, String>()
            snapshot.appendSections(sections.map(\.id))
            var shown: [String: String] = [:]
            for section in sections {
                var used: [String: Int] = [:]
                let keys = section.entries.map { entry in
                    let key = "\(section.id)|\(entry.key)"
                    used[key, default: 0] += 1
                    return used[key] == 1 ? key : "\(key)#\(used[key] ?? 0)"
                }
                snapshot.appendItems(keys, toSection: section.id)
                for (key, entry) in zip(keys, section.entries) {
                    var signature = entry.signature(today: day?.today ?? LocalDate(.now, in: .current))
                    if case .item(let row) = entry {
                        signature +=
                            "/\(row.item.subItemCount != nil)/\(choices?.showsSubtasks(of: row.item, at: section.place) == true)/\(PhoneRowText.task(of: row)?.string ?? "")"
                    }
                    shown[key] = signature
                }
            }
            let changed = snapshot.itemIdentifiers.filter { signatures[$0] != nil && signatures[$0] != shown[$0] }
            signatures = shown
            let heading = { (section: PhoneTableSection) in "\(section.lines)\u{1F}\(section.action?.title ?? "")" }
            let retitled = sections.filter { section in headings[section.id].map { $0 != heading(section) } ?? false }.map(\.id)
            headings = Dictionary(sections.map { ($0.id, heading($0)) }, uniquingKeysWith: { first, _ in first })
            let isSame =
                snapshot.sectionIdentifiers == source.snapshot().sectionIdentifiers
                && snapshot.itemIdentifiers == source.snapshot().itemIdentifiers
            guard !isSame || !changed.isEmpty || !retitled.isEmpty else { return }
            snapshot.reconfigureItems(changed)
            snapshot.reloadSections(retitled.filter(source.snapshot().sectionIdentifiers.contains))
            source.apply(snapshot, animatingDifferences: animated)
            // A row drawn again may take another form, and so another height.
            if !changed.isEmpty { view?.performBatchUpdates(nil) }
        }

        /// The part at `index`, or nil while the table is asking about one that's just gone.
        private func part(_ index: Int) -> PhoneTableSection? {
            sections.indices.contains(index) ? sections[index] : nil
        }

        private func entry(at path: IndexPath) -> PhoneTableEntry? {
            guard sections.indices.contains(path.section), sections[path.section].entries.indices.contains(path.row) else { return nil }
            return sections[path.section].entries[path.row]
        }

        private func row(at path: IndexPath) -> ListRow? {
            if case .item(let row) = entry(at: path) { row } else { nil }
        }

        private func configure(_ cell: PhoneRowCell, at path: IndexPath) {
            guard let day else { return }
            cell.setHighlighted(path == dropTarget, animated: false)
            cell.accessibilityTraits = []
            let place = part(path.section)?.place ?? ""
            switch entry(at: path) {
            case .item(let row):
                let tags = PhoneTags.glance(row.item, under: row.under, today: day.today)
                let item = row.item
                // A task with subtasks the list shows has an arrow, which shows or folds them.
                let opens = item.subItemCount != nil && row.hasSubtasks != false
                let mark: PhoneRowMark =
                    opens
                    ? .arrow(isOpen: choices?.showsSubtasks(of: item, at: place) == true)
                    : item.takesDone
                        ? .circle(isDone: item.isDone)
                        : .note
                let onMark: (() -> Void)? =
                    opens
                    ? { [weak self] in self?.choices?.toggleSubtasks(of: item, at: place) }
                    : item.takesDone && !item.isInTrash
                        ? { [weak self] in
                            guard let self, let store, let day = self.day else { return }
                            undo?.toggleDone([item], today: day.today, in: store)
                        } : nil
                cell.show(
                    title: PhoneRowText.title(of: row, today: day.today), details: PhoneRowText.details(tags), task: PhoneRowText.task(of: row),
                    room: row.isSubItem ? Spacing.nestedRowRoom : Spacing.rowRoom, depth: row.depth, mark: mark, onMark: onMark)
                cell.selectionStyle = .default
                cell.accessibilityLabel = ([row.item.displayTitle] + tags.map(\.spoken)).joined(separator: ", ")
            case .other(_, let title, let details, let mark, _, let tap):
                cell.show(title: title, details: details, mark: mark)
                cell.selectionStyle = tap == nil ? .none : .default
                cell.accessibilityLabel = nil
            case .day(_, let title):
                cell.show(title: title, details: nil, room: PhoneRowHeight.dayAbove)
                cell.selectionStyle = .none
                cell.accessibilityLabel = nil
                cell.accessibilityTraits = .header
            case nil:
                break
            }
        }

        // MARK: Headings and taps

        func tableView(_ view: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
            switch entry(at: path) {
            case .day: return PhoneRowHeight.day
            case .other(_, _, let details, _, _, _): return PhoneRowHeight.item(task: false, details: details != nil, nested: false)
            case .item(let row):
                return PhoneRowHeight.item(
                    task: PhoneRowText.task(of: row) != nil,
                    details: !PhoneTags.glance(row.item, under: row.under, today: day?.today ?? LocalDate(.now, in: .current)).isEmpty,
                    nested: row.isSubItem)
            default: return PhoneRowHeight.row
            }
        }

        func tableView(_ view: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
            PhoneRowHeight.header(lines: part(section)?.lines ?? [])
        }

        func tableView(_ view: UITableView, viewForHeaderInSection section: Int) -> UIView? {
            guard let lines = part(section)?.lines, !lines.isEmpty,
                let header = view.dequeueReusableHeaderFooterView(withIdentifier: PhoneHeaderView.identifier) as? PhoneHeaderView
            else { return nil }
            header.show(self.lines(of: section, in: view) ?? lines, action: part(section)?.action)
            return header
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let view = scrollView as? UITableView else { return }
            for section in sections.indices {
                guard let lines = lines(of: section, in: view), let header = view.headerView(forSection: section) as? PhoneHeaderView else {
                    continue
                }
                header.show(lines, action: part(section)?.action)
            }
        }

        /// The heading's lines for a part with days among its rows, the last naming the latest day
        /// whose line has scrolled up under the heading, or nil for a part with none.
        private func lines(of section: Int, in view: UITableView) -> [PhoneListPart.Line]? {
            guard let part = part(section), let last = part.lines.last, last.isSub,
                part.entries.contains(where: { if case .day = $0 { true } else { false } })
            else { return nil }
            let heading = view.rectForHeader(inSection: section)
            let top = view.contentOffset.y + view.adjustedContentInset.top
            let edge = min(max(heading.minY, top), view.rect(forSection: section).maxY - heading.height) + heading.height
            var name = last.name
            for (row, entry) in part.entries.enumerated() {
                guard case .day(_, let title) = entry else { continue }
                guard view.rectForRow(at: IndexPath(row: row, section: section)).midY <= edge else { break }
                name = title.string
            }
            return part.lines.dropLast() + [.init(name: name, isSub: true, isDay: true)]
        }

        func tableView(_ view: UITableView, willSelectRowAt path: IndexPath) -> IndexPath? {
            if case .day = entry(at: path) { return nil }
            return path
        }

        func tableView(_ view: UITableView, didSelectRowAt path: IndexPath) {
            view.deselectRow(at: path, animated: true)
            switch entry(at: path) {
            case .item(let row): table?.open(row.item.id)
            case .other(_, _, _, _, _, let tap): tap?()
            case .day: break
            case nil: break
            }
        }

        // MARK: Swipes

        private func configuration(_ swipes: [PhoneSwipe]) -> UISwipeActionsConfiguration? {
            swipes.isEmpty
                ? nil
                : UISwipeActionsConfiguration(
                    actions: swipes.map { swipe in
                        let action = UIContextualAction(style: swipe.isDestructive ? .destructive : .normal, title: swipe.title) { _, _, done in
                            swipe.action()
                            done(true)
                        }
                        action.image = UIImage(systemName: swipe.symbol)
                        return action
                    })
        }

        func tableView(_ view: UITableView, leadingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
            guard let item = row(at: path)?.item, item.takesDone, !item.isInTrash else { return nil }
            return configuration([
                PhoneSwipe(title: item.isDone ? "Not Done" : "Done", symbol: "checkmark.circle") { [weak self] in
                    guard let self, let store, let day else { return }
                    undo?.toggleDone([item], today: day.today, in: store)
                }
            ])
        }

        func tableView(_ view: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
            guard let item = row(at: path)?.item, let store, let day, let undo, let moving else { return nil }
            return configuration(PhoneSwipe.standard(for: item, today: day.today, undo: undo, moving: moving, in: store))
        }

        // MARK: Context menus

        /// An item's row's menu: Done or Not Done; Show Details; the moves its swipes have; New
        /// Subtask, Add Attachment with where from, and Raise At…; Schedule for Today; and Move to
        /// Trash last. An item in the Trash, or under a task there, has only Show Details and its
        /// swipes.
        func tableView(_ view: UITableView, contextMenuConfigurationForRowAt path: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
            guard let item = row(at: path)?.item, let store, let day, let undo, let moving, let rowSheets else { return nil }
            let swipes = PhoneSwipe.standard(for: item, today: day.today, undo: undo, moving: moving, in: store)
            let isLocked = item.isInTrash
            let action = { (title: String, symbol: String, isDestructive: Bool, act: @escaping () -> Void) in
                UIAction(title: title, image: UIImage(systemName: symbol), attributes: isDestructive ? .destructive : []) { _ in act() }
            }
            var groups: [[UIMenuElement]] = []
            if item.takesDone, !isLocked {
                groups.append([
                    action(ItemAction.doneName(isDone: item.isDone), item.isDone ? "circle" : "checkmark.circle", false) {
                        undo.toggleDone([item], today: day.today, in: store)
                    }
                ])
            }
            groups.append([action("Show Details", "info.circle", false) { rowSheets.sheet = .details(item) }])
            groups.append(swipes.filter { !$0.isDestructive }.map { action($0.title, $0.symbol, false, $0.action) })
            if !isLocked {
                var adding: [UIMenuElement] = []
                if item.takesSubItems {
                    adding.append(action("New Subtask", "plus", false) { rowSheets.sheet = .newSubtask(item) })
                }
                adding.append(
                    UIMenu(
                        title: "Add Attachment", image: UIImage(systemName: "paperclip"),
                        children: PhoneAttachmentState.Source.available.map { source in
                            action(source.title, source.symbol, false) { rowSheets.attach(to: item, from: source) }
                        }))
                if item.inspectableFields.contains(.raiseAt) {
                    adding.append(action(ItemField.raiseAt.placeholder + "…", ItemField.raiseAt.symbol, false) { rowSheets.sheet = .raiseAt(item) })
                }
                groups.append(adding)
                if MoveSteps.steps(for: item, to: .today, today: day.today, doneSince: nil)?.isEmpty == false {
                    groups.append([
                        action(ItemAction.today.name(for: [item]), ItemField.scheduled.symbol, false) {
                            undo.scheduleForToday(item, today: day.today, in: store)
                        }
                    ])
                }
            }
            groups.append(swipes.filter(\.isDestructive).map { action($0.title, $0.symbol, true, $0.action) })
            let menus = groups.filter { !$0.isEmpty }.map { UIMenu(options: .displayInline, children: $0) }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: menus) }
        }

        // MARK: Dragging

        func tableView(_ view: UITableView, itemsForBeginning session: UIDragSession, at path: IndexPath) -> [UIDragItem] {
            guard part(path.section)?.drags == true, let row = row(at: path) else { return [] }
            lifted = (row.item, path)
            let item = UIDragItem(itemProvider: NSItemProvider())
            item.localObject = row.item.id
            return [item]
        }

        func tableView(_ view: UITableView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
            true
        }

        func tableView(_ view: UITableView, dragSessionWillBegin session: UIDragSession) {
            dragging = lifted
        }

        func tableView(_ view: UITableView, dragSessionDidEnd session: UIDragSession) {
            dragging = nil
            lifted = nil
            guard let table else { return }
            sections = table.sections
            show(animated: true)
        }

        func tableView(_ view: UITableView, canHandle session: UIDropSession) -> Bool {
            session.localDragSession != nil
        }

        func tableView(_ view: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath path: IndexPath?)
            -> UITableViewDropProposal
        {
            guard let dragging else { return UITableViewDropProposal(operation: .forbidden) }
            let point = session.location(in: view)
            if let over = view.indexPathForRow(at: point), over != dragging.from, let onto = row(at: over),
                Self.canDrop(dragging.item, onRowOf: onto.item)
            {
                let frame = view.rectForRow(at: over)
                if part(over.section)?.dropsBetween == false || frame.insetBy(dx: 0, dy: frame.height / 4).contains(point) {
                    target(over)
                    return UITableViewDropProposal(operation: onto.item.isMeeting ? .copy : .move, intent: .insertIntoDestinationIndexPath)
                }
            }
            target(nil)
            if let path, part(path.section)?.dropsBetween == true, takes(path.section, from: dragging.from.section) {
                return UITableViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
            }
            return UITableViewDropProposal(operation: .cancel)
        }

        func tableView(_ view: UITableView, dropSessionDidExit session: UIDropSession) {
            target(nil)
        }

        func tableView(_ view: UITableView, dropSessionDidEnd session: UIDropSession) {
            target(nil)
        }

        /// Highlights the row at `path` as where a drop would go, and no other.
        private func target(_ path: IndexPath?) {
            guard path != dropTarget else { return }
            if let old = dropTarget { view?.cellForRow(at: old)?.setHighlighted(false, animated: true) }
            if let path { view?.cellForRow(at: path)?.setHighlighted(true, animated: true) }
            dropTarget = path
        }

        func tableView(_ view: UITableView, performDropWith coordinator: UITableViewDropCoordinator) {
            target(nil)
            guard let dragging, let store, let dropped = coordinator.items.first?.dragItem else { return }
            if coordinator.proposal.intent == .insertIntoDestinationIndexPath {
                guard let path = coordinator.destinationIndexPath, let target = row(at: path) else { return }
                coordinator.drop(dropped, intoRowAt: path, rect: CGRect(origin: .zero, size: view.rectForRow(at: path).size))
                if target.item.isMeeting {
                    guard let step = Raisings.add([dragging.item], at: target.item, in: store) else { return }
                    try? store.save()
                    undo?.record([step], named: ItemField.raiseAt.undoName, in: store)
                    return
                }
                guard let dropped = Clarifier.drop([dragging.item], onto: target.item) else { return }
                try? store.save()
                undo?.record([dropped.undo], named: dropped.name, in: store)
            } else if let path = coordinator.destinationIndexPath, part(path.section) != nil, entry(at: dragging.from) != nil {
                let from = dragging.from
                let index = path.section == from.section && from.row < path.row ? path.row + 1 : path.row
                if let dropped = place(dragging.item, at: index, inPart: path.section, from: sections[from.section].group) {
                    try? store.save()
                    undo?.record([dropped.undo], named: dropped.name, in: store)
                    let moved = sections[from.section].entries.remove(at: from.row)
                    sections[path.section].entries.insert(moved, at: min(path.row, sections[path.section].entries.count))
                    show(animated: true)
                }
                coordinator.drop(dropped, toRowAt: path)
            }
        }

        /// Whether `item` dropped on `target`'s row can go there: raised at a meeting, or under
        /// anything else.
        private static func canDrop(_ item: Item, onRowOf target: Item) -> Bool {
            target.isMeeting ? Raisings.canAdd([item], at: target) : Clarifier.canMake(item, aSubItemOf: target)
        }

        /// Whether the part takes rows dragged from `part`: it's the same one, or a group rows can be
        /// moved into.
        private func takes(_ part: Int, from other: Int) -> Bool {
            part == other || self.part(part)?.group.map { !$0.headings.isEmpty } ?? false
        }

        /// Puts `item` at `index` in the part, moving it into the part's group when it was dragged
        /// from another (`Clarifier.drop`). Nil when nothing changes.
        private func place(_ item: Item, at index: Int, inPart part: Int, from: DropGroup?) -> Clarifier.Drop? {
            let section = sections[part]
            return Clarifier.drop([item], at: index, in: section.rows, of: sections.filter(\.drags).map(\.rows), into: section.group, from: from)
        }
    }
}

/// Rows' and headings' heights: an item's or event's row by its form, worked out from the fonts, so
/// the table never estimates them and nothing changes size as it scrolls.
enum PhoneRowHeight {
    /// Above and below a heading's text, inside its band.
    static let headerPadding: CGFloat = 12

    /// An item's row, by its form: a line of its title, after the task's line when it shows one and
    /// before a line of its details when it has any, 2 points between lines, and its room above and
    /// below, less for a nested row; at least 44 points, to be touched easily.
    static func item(task: Bool, details: Bool, nested: Bool) -> CGFloat {
        var lines = PhoneRowText.titleLine
        if task { lines += PhoneRowText.detailLine + Spacing.tagLine }
        if details { lines += Spacing.tagLine + PhoneRowText.detailLine }
        let room = nested ? Spacing.nestedRowRoom : Spacing.rowRoom
        return max(ceil(lines + 2 * room), 44)
    }

    /// What the table takes a row to be before it's asked: a title and a line of details.
    static var row: CGFloat { item(task: false, details: true, nested: false) }

    /// Above a day's name over its events, and the line it's on, with the 2 points between lines
    /// below.
    static let dayAbove: CGFloat = 16
    static var day: CGFloat { ceil(dayAbove + PhoneRowText.dayFont.lineHeight + Spacing.tagLine) }

    static func header(lines: [PhoneListPart.Line]) -> CGFloat {
        guard !lines.isEmpty else { return .leastNormalMagnitude }
        let text = lines.reduce(0) { $0 + ceil(PhoneRowText.font(of: $1).lineHeight) }
        return text + 2 * headerPadding
    }
}
