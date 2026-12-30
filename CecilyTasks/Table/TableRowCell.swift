import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A cell of the item table, reporting when what it shows changes height.
class TableRowCell: NSTableCellView {
    /// Told when what it shows or its width has changed, after it's drawn again.
    var onChange: () -> Void = {}

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            if backgroundStyle != oldValue { render() }
        }
    }

    var style: RowStyle { RowStyle(isEmphasized: backgroundStyle == .emphasized) }

    /// How many times it's been drawn, so only the latest drawing's changes draw it again.
    private var drawing = 0

    #if DEBUG
        /// How many times any row has been drawn, for tests that measure redrawing.
        static var renders = 0
    #endif

    /// Works out what it shows, watching what it reads, and draws it again when that's changed;
    /// returns whether it did. It's told again when what it read changes.
    @discardableResult func render() -> Bool {
        drawing += 1
        let watcher = Watcher(cell: self, drawing: drawing)
        var drew = false
        withObservationTracking {
            drew = build()
        } onChange: {
            Task { @MainActor in watcher.changed() }
        }
        guard drew else { return false }
        #if DEBUG
            Self.renders += 1
        #endif
        needsLayout = true
        return true
    }

    /// Draws what changed, unless its table holds its changes: then it waits for the table to
    /// catch up, which gives it what it shows again.
    fileprivate func changed(since drawing: Int) {
        guard drawing == self.drawing, !(table?.isHolding ?? false), render() else { return }
        onChange()
    }

    /// The table it's in.
    var table: ItemTableView? {
        var view = superview
        while let current = view {
            if let table = current as? ItemTableView { return table }
            view = current.superview
        }
        return nil
    }

    /// Makes its views from what it shows, and returns whether it did: false when nothing it
    /// shows has changed since it last did.
    func build() -> Bool { false }

    /// Lays out its views at `width`, returning its height.
    @discardableResult func place(width: CGFloat) -> CGFloat { 0 }

    /// The width it was last laid out at.
    private var laidOutWidth: CGFloat = 0

    /// Lays out its views, and tells `onChange` when its width has changed, since its height
    /// may have too.
    override func layout() {
        super.layout()
        place(width: bounds.width)
        guard bounds.width > 0, bounds.width != laidOutWidth else { return }
        laidOutWidth = bounds.width
        onChange()
    }
}

/// Draws a cell again when what one of its drawings read changes.
private final class Watcher: @unchecked Sendable {
    weak var cell: TableRowCell?
    let drawing: Int

    init(cell: TableRowCell, drawing: Int) {
        self.cell = cell
        self.drawing = drawing
    }

    @MainActor func changed() {
        cell?.changed(since: drawing)
    }
}
