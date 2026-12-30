import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The item whose row's Move To… was chosen, while the lists to move it to are shown.
@Observable
final class PhoneMoving {
    var item: Item?
}

extension PhoneSwipe {
    /// What a swipe to the left shows on an item's row, on every list: Move to Trash; Tasks from
    /// the Inbox, Take Back from Waiting, or Activate from Someday; and Move To…, which shows the
    /// lists to choose from. An item in the Trash has Put Back, and one under a task in the Trash
    /// has nothing. Each is a step that can be undone.
    static func standard(for item: Item, today: LocalDate, undo: PhoneUndo, moving: PhoneMoving, in context: ModelContext) -> [PhoneSwipe] {
        if item.isTrashed {
            return [
                PhoneSwipe(title: "Put Back", symbol: "arrow.uturn.backward") {
                    let step = Clarifier.Undo([item], title: item.title)
                    TrashList.putBack(item)
                    try? context.save()
                    undo.record(
                        [step], named: "Put Back", saying: "Put back in " + (item.list == .inbox ? "the Inbox" : item.list.listName), in: context)
                }
            ]
        }
        guard !item.isInTrash else { return [] }
        var swipes = [
            PhoneSwipe(title: "Move to Trash", symbol: "trash", isDestructive: true) {
                file(item, .trash, today: today, undo: undo, in: context)
            }
        ]
        switch item.list {
        case .inbox:
            swipes.append(PhoneSwipe(title: "Tasks", symbol: "checklist") { file(item, .action, today: today, undo: undo, in: context) })
        case .waiting:
            swipes.append(
                PhoneSwipe(title: "Take Back", symbol: "arrow.uturn.backward") {
                    let filled = RequiredDetails.current(in: context).fillDefaults([item], into: .action)
                    let step = Clarifier.takeBack([item])
                    try? context.save()
                    undo.record(filled + [step], named: "Take Back", saying: "Taken back", in: context)
                })
        case .someday:
            swipes.append(
                PhoneSwipe(title: "Activate", symbol: "checklist") {
                    let filled = RequiredDetails.current(in: context).fillDefaults([item], into: .action)
                    let step = Clarifier.activate([item])
                    try? context.save()
                    undo.record(filled + [step], named: "Activate", saying: "Moved to Tasks", in: context)
                })
        case .action, .reference, .trash:
            break
        }
        swipes.append(PhoneSwipe(title: "Move To…", symbol: "tray.2") { moving.item = item })
        return swipes
    }

    private static func file(_ item: Item, _ destination: ClarifyOutcome.Destination, today: LocalDate, undo: PhoneUndo, in context: ModelContext) {
        let filled = destination.list.map { RequiredDetails.current(in: context).fillDefaults([item], into: $0) } ?? []
        let step = Clarifier.file(item, ClarifyOutcome(destination), today: today)
        try? context.save()
        undo.record(filled + [step], named: destination.undoName, saying: destination.doneMessage, in: context)
    }
}

/// The lists an item can be moved to, as Details has them, in a sheet.
struct PhoneMoveToSheet: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PhoneListChoice(item: item, title: "Move To")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(SheetWords.dont("Move To")) { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
