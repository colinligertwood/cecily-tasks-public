import Foundation
import SwiftData

@testable import TasksCore

extension ModelContext {
    /// Inserts a task named `title` in Actions, to give subtasks, with one subtask when
    /// `withSubtask`, so it's a project.
    @discardableResult
    func insertProject(_ title: String, withSubtask: Bool = false) -> Item {
        let project = Item(title: title, bucket: .action)
        insert(project)
        if withSubtask {
            let subtask = Item(title: "First step of \(title)", bucket: .action)
            insert(subtask)
            subtask.parent = project
        }
        return project
    }
}

extension Item {
    /// An item shown in `list`: one in Waiting is in Actions waiting for Sam, and one in the Trash
    /// is in the Inbox, trashed now.
    convenience init(title: String, list: Bucket) {
        self.init(title: title, bucket: list)
        switch list {
        case .waiting: waitingOn = "Sam"
        case .trash: trashedAt = .now
        default: break
        }
    }

    /// Open in Actions' place.
    var isActive: Bool { status == .open && bucket == .action }
}

extension SubtaskRows {
    /// Every task's subtasks nested under it, hidden ones too, and a subtask whose task isn't
    /// listed on its own.
    static var nested: SubtaskRows {
        SubtaskRows(nests: true, standsAlone: true, today: LocalDate(2026, 10, 21), doneSince: .distantPast, showsHidden: true)
    }
}
