import SwiftUI
import TasksCore

/// The sheets and panels an item's commands open: who it's waiting for, the details a list
/// requires, adding attachments and saving an export, each in the window it was asked for in.
private struct ItemSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: isAskingWaitingFor) {
                WaitingForSheet(items: model.askingWaitingFor ?? [])
            }
            .sheet(isPresented: isAskingRequired) {
                if let ask = model.askingRequired { RequiredDetailsSheet(ask: ask) }
            }
            .exportSavePanels()
            .attachmentPanels()
    }

    private var isAskingRequired: Binding<Bool> {
        Binding(
            get: { model.askingRequired != nil && model.showsItemSheets(in: path) },
            set: { if !$0 { model.askingRequired = nil } })
    }

    private var isAskingWaitingFor: Binding<Bool> {
        Binding(
            get: { model.askingWaitingFor != nil && model.showsItemSheets(in: path) },
            set: { if !$0 { model.askingWaitingFor = nil } })
    }
}

extension View {
    /// The sheets and panels an item's commands open, for the window this is in.
    func itemSheets() -> some View {
        modifier(ItemSheets())
    }
}
