import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A page whose rows' details are edited on them.
protocol RowEditor: AnyObject {
    /// Edits `request` of `items`, all of them, whose rows it selects.
    func edit(_ request: DetailRequest, of items: [Item])
}

extension ItemTableController {
    /// Edits `request` of `items`, whose rows are selected first: the list, or a detail chosen from
    /// one, in a dialog on the window, and anything else on the first of the rows in sight, or else
    /// on the first of them, scrolled into sight, at the detail's tag, or at the title when the row
    /// has none for it.
    func edit(_ request: DetailRequest, of items: [Item]) {
        guard let table, let model else { return }
        let rows = rows(of: Set(items.map(\.id)))
        guard let first = rows.first else { return }
        let row = rows.first { table.visibleRect.contains(table.rect(ofRow: $0)) } ?? first
        table.scrollRowToVisible(row)
        let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? ItemRowCell
        cell?.layoutSubtreeIfNeeded()
        let symbol = cell.map { table.convert($0.place(of: request), from: $0) }
        if table.selectedRowIndexes != IndexSet(rows) { table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false) }
        if DetailSheet.chooses(request) {
            guard let window = table.window else { return }
            table.editing?.close()
            AppKitPresentation.showSheet(on: window, model: model) { DetailSheet(request: request, items: items, model: model) }
        } else if let symbol {
            table.edit(request, of: items, pointingAt: symbol, model: model)
        }
    }
}

extension ItemTableView {
    /// Edits `field` of `item` from its tag on a row, which is selected first, as a click on it
    /// would: a day or how it repeats in a popover, and a detail chosen from a list in a menu under
    /// the tag. Where the tag is in the table is worked out before the row is selected, since a row
    /// makes its tags again when its selection's colour changes.
    func edit(_ field: ItemField, of item: Item, at tag: NSView, model: AppModel) {
        let frame = convert(tag.bounds, from: tag)
        let symbol = convert((tag as? NSButton)?.cell?.imageRect(forBounds: tag.bounds) ?? tag.bounds, from: tag)
        let row = row(for: tag)
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes([row], byExtendingSelection: false)
        }
        guard !DetailEditor.edits(field) else {
            edit(.field(field), of: [item], pointingAt: symbol, model: model)
            return
        }
        let choices = DetailChoices.choices(for: field, of: [item], model: model) { [weak self] field in
            self?.name(field, for: [item], model: model)
        }
        choices?.popUp(under: frame, in: self)
    }

    /// Edits `request` of `items`, the title, a day or how they repeat, in a popover pointing at
    /// `symbol`, in the table's coordinates, in place of any open already. When the popover that
    /// would open is open already, it only closes. The table holds its changes while a popover is
    /// open, catching up once the last one closes.
    func edit(_ request: DetailRequest, of items: [Item], pointingAt symbol: NSRect, model: AppModel) {
        let ids = Set(items.map(\.id))
        if let open = editing, let edited, edited.items == ids, edited.request == request {
            open.performClose(nil)
            return
        }
        switch request {
        case .title:
            guard let item = items.first else { return }
            present(TitleEditor(item: item), for: request, of: ids, pointingAt: symbol, model: model)
        case .field(let field):
            present(DetailEditor(items: items, field: field), for: request, of: ids, pointingAt: symbol, model: model)
        case .list:
            break
        }
    }

    /// Shows `editor` in a popover pointing at `symbol`, in place of any open already.
    private func present(_ editor: some View, for request: DetailRequest, of items: Set<UUID>, pointingAt symbol: NSRect, model: AppModel) {
        let presentation = AppKitPresentation()
        let content = StoreContent(model: model, path: model.activeWindow, rebuildsForOutsideSaves: false) {
            editor.environment(\.appKitPresentation, presentation)
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        presentation.popover = popover
        let open = editing
        editing = popover
        edited = (items, request)
        open?.close()
        popover.show(relativeTo: symbol, of: self, preferredEdge: .maxY)
    }

    /// Names a new area, context or person for `items`, in a sheet on the table's window, once
    /// the menu asking for it has closed.
    private func name(_ field: ItemField, for items: [Item], model: AppModel) {
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            AppKitPresentation.showSheet(on: window, model: model) { NewRecordSheet(items: items, field: field) }
        }
    }
}

extension ItemTableView: NSPopoverDelegate {
    /// Stops holding the table's changes once the popover editing one of its rows has closed,
    /// unless another has taken its place.
    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, popover === editing else { return }
        editing = nil
        edited = nil
        (delegate as? ItemTableController)?.catchUp()
    }
}

/// An item's title in a popover on its row, saved on Return or Escape, which close it, and when it
/// closes any other way.
private struct TitleEditor: View {
    let item: Item
    @Environment(AppModel.self) private var model
    private let dismiss = CloseEditor()
    @State private var takesCursor = false

    var body: some View {
        DoneTypingField("Title", text: item.title, axis: .vertical, kind: .heading, focusRequest: $takesCursor, done: { dismiss() }) { title in
            model.edit([item], named: "Change Title") { $0.setTitle(title) }
        }
        .frame(width: Spacing.titleEditorWidth, alignment: .leading)
        .padding()
        .onAppear { takesCursor = true }
    }
}
