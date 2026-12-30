import AppKit

/// A window's columns side by side, the last of them in the Mac's place for an inspector, which
/// View ▸ Show Inspector (`toggleInspector(_:)`) shows and hides when it can be hidden.
final class ColumnsController: NSSplitViewController {
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        let isValid = super.validateUserInterfaceItem(item)
        guard item.action == #selector(toggleInspector(_:)) else { return isValid }
        let canHide = splitViewItems.last?.canCollapse == true
        (item as? NSMenuItem)?.title = canHide && splitViewItems.last?.isCollapsed == false ? "Hide Inspector" : "Show Inspector"
        return isValid && canHide
    }
}
