import SwiftData
import SwiftUI
import TasksCore

/// What an item's row menu shows for the item, from the app's root, so it stays while the row
/// scrolls away or leaves its list: its details, the meetings to raise it at, or a new subtask;
/// or the camera, scanner or picker for its attachments.
@MainActor
@Observable
final class PhoneRowSheets {
    enum Sheet: Identifiable {
        case details(Item)
        case raiseAt(Item)
        case newSubtask(Item)

        var id: String {
            switch self {
            case .details(let item): "details/\(item.id)"
            case .raiseAt(let item): "raiseAt/\(item.id)"
            case .newSubtask(let item): "newSubtask/\(item.id)"
            }
        }
    }

    var sheet: Sheet?
    /// The item the attachments' camera, scanner or picker adds to.
    private(set) var attaching: Item?
    let attachments = PhoneAttachmentState()

    /// Shows `source`'s camera, scanner or picker, adding what it gives to `item`.
    func attach(to item: Item, from source: PhoneAttachmentState.Source) {
        attaching = item
        attachments.source = source
    }
}

extension View {
    /// The sheets and pickers an item's row menu shows, from `sheets`.
    func rowSheets(_ sheets: PhoneRowSheets) -> some View {
        modifier(PhoneRowSheetsModifier(sheets: sheets))
    }
}

private struct PhoneRowSheetsModifier: ViewModifier {
    @Bindable var sheets: PhoneRowSheets

    func body(content: Content) -> some View {
        content
            .sheet(item: $sheets.sheet) { sheet in
                switch sheet {
                case .details(let item):
                    PhoneItemInspector(item: item)
                case .raiseAt(let item):
                    PhoneRowSheet {
                        PhoneRaiseAtList(item: item)
                    }
                case .newSubtask(let item):
                    PhoneNewItemView(task: item)
                }
            }
            .attachmentSheets(for: sheets.attaching, state: sheets.attachments)
    }
}

/// A page of the row menu's in a sheet, with Done.
private struct PhoneRowSheet<Page: View>: View {
    @ViewBuilder let page: () -> Page
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            page()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
