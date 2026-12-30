import AppKit
import CecilyKit
import TasksCore

/// A strip across the top of a list page, under the toolbar, on the page: its content as
/// wide as the page, and a line under it. It's as tall as its content asks to be.
final class StripView: NSView {
    let content: NSView

    init(content: NSView) {
        self.content = content
        super.init(frame: .zero)
        let line = NSBox()
        line.boxType = .separator
        for part in [content, line] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: line.topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }
}

/// A strip's content that lines up with the rows of the list under it, through its `rowInsets`.
protocol RowAligned: NSView {
    var rowInsets: RowInsets { get }
}

/// How far in from a view's edges the content of the rows of the list under it starts and ends,
/// for a strip's content to line up with them: `margin` on each side until there are rows to line
/// up with. They're worked out again once the window has been laid out, as the list's rows are
/// laid out with it, and `changed` is called when they move.
final class RowInsets {
    /// Where the content of the rows starts and ends, in the window's coordinates; nil while
    /// there's no list to line up with.
    var rowEdges: (() -> ClosedRange<CGFloat>?)? {
        didSet { updateSoon() }
    }
    private(set) var left: CGFloat
    private(set) var right: CGFloat
    private weak var view: NSView?
    private let changed: () -> Void
    private var isUpdating = false

    init(of view: NSView, margin: CGFloat, changed: @escaping () -> Void) {
        self.view = view
        left = margin
        right = margin
        self.changed = changed
    }

    /// Works the insets out again once the window has been laid out.
    func updateSoon() {
        guard rowEdges != nil, !isUpdating else { return }
        isUpdating = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            isUpdating = false
            update()
        }
    }

    private func update() {
        guard let view, view.window != nil, let edges = rowEdges?() else { return }
        let frame = view.convert(view.bounds, to: nil)
        let left = max(edges.lowerBound - frame.minX, 0)
        let right = max(frame.maxX - edges.upperBound, 0)
        guard abs(left - self.left) > 0.5 || abs(right - self.right) > 0.5 else { return }
        self.left = left
        self.right = right
        changed()
    }
}

extension NSTableView {
    /// Where a row's content starts and ends, in the window's coordinates: the edges of `row`'s
    /// cell, or without one, where a cell's would be.
    func contentEdges(row: Int?) -> ClosedRange<CGFloat>? {
        guard window != nil, numberOfColumns > 0 else { return nil }
        let cell =
            row.map { frameOfCell(atColumn: 0, row: $0) } ?? rect(ofColumn: 0).insetBy(dx: cellRoom, dy: 0)
        let frame = convert(cell, to: nil)
        return frame.width > 0 ? frame.minX...frame.maxX : nil
    }

    /// The room on each side of a cell in its column: AppKit's own in an inset table, whatever the
    /// space between its cells, and otherwise half of that space.
    var cellRoom: CGFloat { effectiveStyle == .inset ? Self.insetCellRoom : intercellSpacing.width / 2 }

    /// The room on each side of an inset table's cells, as AppKit lays out a table with one row.
    private static let insetCellRoom: CGFloat = {
        let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        table.style = .inset
        table.addTableColumn(NSTableColumn(identifier: .init("column")))
        let rows = OneRow()
        table.dataSource = rows
        table.reloadData()
        return withExtendedLifetime(rows) { table.frameOfCell(atColumn: 0, row: 0).minX - table.rect(ofColumn: 0).minX }
    }()
}

private final class OneRow: NSObject, NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { 1 }
}
