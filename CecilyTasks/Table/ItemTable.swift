import AppKit
import CecilyKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// An `ItemTableList` in SwiftUI, with the model, the table's actions and the page's details from
/// the environment.
struct ItemTable: NSViewRepresentable {
    let sections: [ItemTableSection]
    var values: [UUID: RowValue] = [:]
    @Binding var selection: Set<UUID>
    var project: Item?
    var drags = true
    var takesKeyboard = true
    var fitsRows: ((CGFloat) -> Void)?
    var reorder: (([ItemsDrag], Int, [ListRow]) -> Void)?
    var raisesRows = false
    var takesRows: TableDrop?
    var tiles = false
    var margin: CGFloat = Spacing.large
    var wrapsTitles = false
    var keyboardRequest = 0
    @Environment(AppModel.self) private var model
    @Environment(\.itemTableActions) private var actions

    private var list: ItemTableList {
        let selection = $selection
        return ItemTableList(
            model: model, sections: sections, values: values, selection: selection.wrappedValue,
            select: { selection.wrappedValue = $0 }, actions: actions, project: project, drags: drags,
            takesKeyboard: takesKeyboard, fitsRows: fitsRows, reorder: reorder,
            raisesRows: raisesRows, takesRows: takesRows, tiles: tiles, margin: margin, wrapsTitles: wrapsTitles,
            keyboardRequest: keyboardRequest)
    }

    func makeCoordinator() -> ItemTableController { ItemTableController() }

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSScrollView {
        context.coordinator.update(list)
        return context.coordinator.scrollView
    }

    func updateNSView(_ scroll: NSScrollView, context: NSViewRepresentableContext<Self>) {
        context.coordinator.update(list)
    }
}
