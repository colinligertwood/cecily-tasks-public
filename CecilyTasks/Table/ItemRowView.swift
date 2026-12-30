import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A row, with no line between it and the next, set apart by the room around its lines; or a
/// part's heading. As a tile, an item's row is a rounded card with room around it, selected and
/// targeted for a drop in its own shape.
final class ItemRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("ItemRowView")
    /// The room around a tile, inside its row: between two tiles, twice its height.
    static let tileInset = NSSize(width: Spacing.small, height: Spacing.tight)
    static let tileRadius = Spacing.small

    private let tile = NSBox()

    /// Whether an item's row is drawn as a tile.
    var isTile = false {
        didSet {
            guard isTile != oldValue else { return }
            showBackground()
            needsLayout = true
        }
    }

    override var isTargetForDropOperation: Bool {
        didSet { showBackground() }
    }

    override var isEmphasized: Bool {
        didSet { showBackground() }
    }

    private var tileFrame: NSRect {
        bounds.insetBy(dx: Self.tileInset.width, dy: Self.tileInset.height)
    }

    /// Whether it's a heading's row.
    var isHeading = false {
        didSet { showBackground() }
    }

    override var isSelected: Bool {
        didSet { showBackground() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        tile.boxType = .custom
        tile.cornerRadius = Self.tileRadius
        tile.isHidden = true
        addSubview(tile)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not made from an archive")
    }

    /// A board's lane, behind its tiles: the grey behind a document's pages.
    static let lane = NSColor.underPageBackgroundColor
    /// A tile on the lane, raised from it: the content's own background in light, and the system's
    /// faint fill over the lane in dark, where the content's background is darker than the lane.
    static let card = NSColor(name: "card") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .tertiarySystemFill : .controlBackgroundColor
    }

    private func showBackground() {
        let isItemTile = isTile && !isHeading
        tile.isHidden = !isItemTile
        tile.fillColor =
            isSelected
            ? (isEmphasized ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
            : isTargetForDropOperation ? DropLook.fill : Self.card
        tile.borderColor = isTargetForDropOperation ? DropLook.outline : isSelected ? .clear : .separatorColor
        tile.borderWidth = isTargetForDropOperation ? DropLook.outlineWidth : 1
    }

    override func layout() {
        super.layout()
        tile.frame = tileFrame
    }

    /// A tile shows its selection in its own shape, by its fill.
    override func drawSelection(in dirtyRect: NSRect) {
        guard !isTile || isHeading else { return }
        super.drawSelection(in: dirtyRect)
    }

    /// A tile shows a drop onto it in its own shape, by its border.
    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {
        guard !isTile else { return }
        super.drawDraggingDestinationFeedback(in: dirtyRect)
    }
}
