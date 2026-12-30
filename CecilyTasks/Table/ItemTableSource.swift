import AppKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// An item table's rows as AppKit's diffable data source keeps them, with the drags and drops,
/// which its coordinator handles.
final class ItemTableSource: NSTableViewDiffableDataSource<Int, ItemTableController.Entry> {
    weak var coordinator: ItemTableController?

    nonisolated override init(tableView: NSTableView, cellProvider: @escaping CellProvider) {
        super.init(tableView: tableView, cellProvider: cellProvider)
    }

    @objc func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        coordinator?.tableView(tableView, pasteboardWriterForRow: row)
    }

    @objc(tableView:draggingSession:endedAtPoint:operation:)
    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        coordinator?.tableView(tableView, draggingSession: session, endedAt: screenPoint, operation: operation)
    }

    @objc(tableView:draggingSession:willBeginAtPoint:forRowIndexes:)
    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
    ) {
        coordinator?.tableView(tableView, draggingSession: session, willBeginAt: screenPoint, forRowIndexes: rowIndexes)
    }

    @objc func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        coordinator?.tableView(tableView, validateDrop: info, proposedRow: row, proposedDropOperation: proposedDropOperation) ?? []
    }

    @objc func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        coordinator?.tableView(tableView, acceptDrop: info, row: row, dropOperation: dropOperation) ?? false
    }
}
