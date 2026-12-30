import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Closes the editor or sheet it's in: the popover or sheet AppKit shows it in, when it's shown
/// by AppKit, or else SwiftUI's own `dismiss`, which closes only what SwiftUI presents.
struct CloseEditor: DynamicProperty {
    @Environment(\.appKitPresentation) private var presentation
    @Environment(\.dismiss) private var dismiss

    /// Closes it, then calls `then`, once a sheet AppKit shows has gone.
    func callAsFunction(then: (() -> Void)? = nil) {
        if let presentation {
            presentation.sheetClosed = then
            presentation.close()
        } else {
            dismiss()
            then?()
        }
    }
}

/// The popover or sheet AppKit shows an editor in.
final class AppKitPresentation {
    weak var popover: NSPopover?
    weak var sheet: NSWindow?
    /// Called once the sheet has closed.
    var sheetClosed: (() -> Void)?

    /// Shows `content` in a sheet on `window`, unless it has one already.
    static func showSheet(on window: NSWindow, model: AppModel, @ViewBuilder _ content: @escaping () -> some View) {
        guard window.attachedSheet == nil else { return }
        let presentation = AppKitPresentation()
        let stored = StoreContent(model: model, path: model.activeWindow, rebuildsForOutsideSaves: false) {
            content().environment(\.appKitPresentation, presentation)
        }
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: stored))
        sheet.isReleasedWhenClosed = false
        presentation.sheet = sheet
        window.beginSheet(sheet) { _ in presentation.sheetClosed?() }
    }

    func close() {
        if let popover {
            popover.performClose(nil)
        } else if let sheet {
            sheet.sheetParent?.endSheet(sheet)
        }
    }
}

extension EnvironmentValues {
    /// Where a detail's editor, or a sheet it opens, is shown, when AppKit shows it.
    @Entry var appKitPresentation: AppKitPresentation? = nil
}
