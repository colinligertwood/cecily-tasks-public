import AppKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// The item table, taking the keyboard commands of a list of items. A key goes through the
/// system's key bindings to its standard action: Return or Enter opens, Delete or ⌘Delete moves
/// to the Trash, Space does a row's action, ← and → go to the day before or after, and Escape clears
/// the selection, or goes on when there's none. Every other key, the arrows up and down among them, goes to the table as it
/// came.
final class ItemTableView: ListTableView {
    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        hideDropOutline()
        super.draggingExited(sender)
    }

    /// NSTableView has no `draggingEnded(_:)` of its own to call.
    override func draggingEnded(_ sender: any NSDraggingInfo) {
        hideDropOutline()
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        hideDropOutline()
        super.concludeDragOperation(sender)
    }

    /// The outline of a tile in the accent colour, where a tile dragged between two will land.
    private lazy var dropOutline: NSBox = {
        let box = NSBox()
        box.boxType = .custom
        box.fillColor = .clear
        box.borderColor = DropLook.outline
        box.borderWidth = DropLook.outlineWidth
        box.cornerRadius = ItemRowView.tileRadius
        box.isHidden = true
        return box
    }()

    /// Shows the outline in the gap at `slot`, a row's frame, with a tile's room around it; moves
    /// it there as the gap moves.
    func showDropOutline(in slot: NSRect) {
        let frame = slot.insetBy(dx: ItemRowView.tileInset.width, dy: ItemRowView.tileInset.height)
        if dropOutline.superview == nil { addSubview(dropOutline, positioned: .below, relativeTo: nil) }
        if dropOutline.isHidden {
            dropOutline.frame = frame
            dropOutline.isHidden = false
        } else if dropOutline.frame != frame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                dropOutline.animator().frame = frame
            }
        }
    }

    func hideDropOutline() {
        dropOutline.isHidden = true
    }

    var actions = ItemTableActions()

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watchWindow()
    }

    /// Whether it has been drawn, so changes to its rows can be seen.
    private(set) var hasDrawn = false

    override func viewWillDraw() {
        hasDrawn = true
        super.viewWillDraw()
    }

    /// Whether the table holds its changes: while another of the app's windows is being worked
    /// in, a row's detail is being edited in a popover on it, or tiles dragged from it are out of
    /// it.
    var isHolding: Bool { InFront.isBehind(window) || editing != nil || isDraggingTiles }

    /// Whether tiles dragged from it are out of it. The table keeps the rows it drags closed up by
    /// their places until the drag ends, so its rows don't change before then.
    var isDraggingTiles = false

    /// The popover open on one of its rows' details, editing it.
    var editing: NSPopover?
    /// The items and the detail the open popover edits.
    var edited: (items: Set<UUID>, request: DetailRequest)?

    private var windowObservers: [NSObjectProtocol] = []

    /// Catches up when its window becomes key, or when the app stops being the one in front.
    private func watchWindow() {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = window.map { InFront.whenInFront($0) { [weak self] in (self?.delegate as? ItemTableController)?.catchUp() } } ?? []
    }

    override func openSelected() {
        if let coordinator = delegate as? ItemTableController { actions.open(coordinator.selection) }
    }

    override func deleteSelected() { actions.delete() }
    override func copySelected() { actions.copy() }
    override func clearSelection() { actions.clear() }

    /// Rows selected in it or in another table sharing its selection, such as another of the
    /// board's columns.
    override var hasSelection: Bool {
        !selectedRowIndexes.isEmpty || !((delegate as? ItemTableController)?.selection ?? []).isEmpty
    }

    override func perform(_ command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveLeft(_:)): actions.arrow(.leftArrow, [])
        case #selector(NSResponder.moveRight(_:)): actions.arrow(.rightArrow, [])
        default: false
        }
    }

    override func typed(_ text: String) -> Bool {
        text == " " && actions.space()
    }
}
