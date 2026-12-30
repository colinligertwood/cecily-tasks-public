import Foundation
import SwiftData

/// Decisions' undos as steps of an `UndoManager`.
@MainActor
public enum UndoSteps {
    /// Registers the decisions' undos with `undoManager`, as one step named `name`, once they're
    /// made and saved. Undoing it puts back what each changed in `context`, saves with `save`, and
    /// registers the redo.
    public static func register(
        _ undos: [Clarifier.Undo], named name: String, in context: ModelContext, with undoManager: UndoManager,
        save: @escaping @MainActor () -> Void
    ) {
        guard !undos.isEmpty else { return }
        undoManager.beginUndoGrouping()
        for undo in undos { register(undo.settled(in: context), named: name, in: context, with: undoManager, save: save) }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    /// Registers `undo`, the change's own way back, as one step named `name`. It's for a change
    /// that records' snapshots can't put back: one whose undo makes again what it took away, as
    /// marking a repeating item not done takes back its next copy, or one that changes records an
    /// item's snapshot doesn't hold, such as its repeat's or its attachments. `undo` registers the
    /// redo the same way.
    public static func register(named name: String, with undoManager: UndoManager, undo: @escaping @MainActor () -> Void) {
        undoManager.registerUndo(withTarget: undoManager) { _ in MainActor.assumeIsolated { undo() } }
        undoManager.setActionName(name)
    }

    /// Registers taking `attachments` off again, once they're added and saved, as one step named
    /// `name`; undoing it registers putting them back. Without an undo manager, nothing is
    /// registered.
    public static func registerAdding(
        _ attachments: [Attachment], named name: String, in context: ModelContext, with undoManager: UndoManager?,
        save: @escaping @MainActor () -> Void
    ) {
        guard let undoManager else { return }
        register(named: name, with: undoManager) {
            deleteAttachments(attachments, named: name, in: context, with: undoManager, save: save)
        }
    }

    /// Deletes `attachments` from `context`, saves with `save`, and registers putting them back on
    /// their items as one step named `name`; undoing it registers deleting them again. False when
    /// none of them is on an item.
    @discardableResult
    public static func deleteAttachments(
        _ attachments: [Attachment], named name: String, in context: ModelContext, with undoManager: UndoManager?,
        save: @escaping @MainActor () -> Void
    ) -> Bool {
        let kept = attachments.compactMap(\.kept)
        guard !kept.isEmpty else { return false }
        attachments.forEach(context.delete)
        save()
        guard let undoManager else { return true }
        register(named: name, with: undoManager) {
            let back = kept.compactMap { $0.putBack(in: context) }
            save()
            registerAdding(back, named: name, in: context, with: undoManager, save: save)
        }
        return true
    }

    /// Makes every step that `change` registers one step named `name`, and gives back what
    /// `change` does.
    public static func grouping<Result>(named name: String, with undoManager: UndoManager?, _ change: () -> Result) -> Result {
        undoManager?.beginUndoGrouping()
        defer {
            undoManager?.setActionName(name)
            undoManager?.endUndoGrouping()
        }
        return change()
    }

    private static func register(
        _ undo: Clarifier.Undo, named name: String, in context: ModelContext, with undoManager: UndoManager,
        save: @escaping @MainActor () -> Void
    ) {
        undoManager.registerUndo(withTarget: context) { context in
            MainActor.assumeIsolated {
                let redo = undo.current(in: context)
                Clarifier.undo(undo, in: context)
                save()
                if let redo { register(redo.settled(in: context), named: name, in: context, with: undoManager, save: save) }
                undoManager.setActionName(name)
            }
        }
    }
}

extension ClarifyOutcome.Destination {
    /// The name of filing an item here, as a step to undo: "File in Someday", "Move to Trash".
    public var undoName: String {
        switch self {
        case .trash: "Move to Trash"
        case .someday: "File in Someday"
        case .reference: "File in Notes"
        case .doneNow: "Mark as Done"
        case .waiting: "File in Waiting"
        case .scheduled: "Schedule for Today"
        case .action: "File in Tasks"
        }
    }
}
