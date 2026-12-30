import AppKit
import CecilyKit
import SwiftUI

/// A bordered list to fill in, drawn as a bordered `List` is but with no table beneath it, so a
/// click on a row's field goes straight into the field. Rows are `fillInRow(_:isSelected:select:)`,
/// which selects a row when it's clicked away from its fields. The list takes the keyboard when
/// it's clicked away from a field, so Delete calls `delete`, as in a table.
struct FillInList<Content: View>: View {
    /// The selected row, scrolled into view when it changes, as a row that's just been added is.
    var selection: UUID?
    var delete: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.vertical, Spacing.tight)
            }
            .onChange(of: selection) { _, id in
                guard let id else { return }
                Task { @MainActor in proxy.scrollTo(id) }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay { Rectangle().strokeBorder(Color(nsColor: .separatorColor)) }
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .onDeleteCommand(perform: delete)
    }
}

extension View {
    /// A row of a `FillInList`: inset as a list's rows are, shaded on alternate rows, and
    /// highlighted while selected. A click on the row away from its fields calls `select`.
    func fillInRow(_ id: UUID, isSelected: Bool, alternate: Bool, select: @escaping () -> Void) -> some View {
        padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.tight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                            .padding(.horizontal, Spacing.tight)
                    } else if alternate {
                        Color(nsColor: NSColor.alternatingContentBackgroundColors.dropFirst().first ?? .clear)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: select)
            }
            .id(id)
    }
}

/// The + / − bar under a `FillInList`: + adds, − removes the selected row. It sits right under
/// the list, the two reading as one.
struct ListBar: View {
    let addHelp: String
    let add: () -> Void
    let removeHelp: String
    let canRemove: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: add) {
                Image(systemName: "plus").frame(width: 26, height: 22)
            }
            .help(addHelp)
            Divider().frame(height: 16)
            Button(action: remove) {
                Image(systemName: "minus").frame(width: 26, height: 22)
            }
            .disabled(!canRemove)
            .help(removeHelp)
            Spacer()
        }
        .buttonStyle(.borderless)
        .background(.quaternary.opacity(0.5))
    }
}
