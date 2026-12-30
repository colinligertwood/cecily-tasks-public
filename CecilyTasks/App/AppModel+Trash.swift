import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Puts the trashed items back in their lists, with their subtasks, as one decision that can
    /// be undone.
    func putBack(_ items: [Item]) {
        let trashed = items.filter(\.isTrashed)
        takingOut(trashed)
        apply(trashed, named: "Put Back") { TrashList.putBack($0) }
    }

    /// Deletes everything in the Trash for good.
    func emptyTrash() {
        TrashList.empty(in: context)
        selection = []
        save()
    }

    /// Deletes what was trashed more than 30 days ago.
    func deleteOldTrash() {
        context.asUpkeep {
            if TrashList.deleteOld(in: context) > 0 { save() }
        }
    }
}
