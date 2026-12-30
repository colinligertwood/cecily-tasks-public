import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Adding and deleting attachments as steps to undo.
@MainActor
struct AttachmentUndoTests {
    let context: ModelContext
    let undoManager = UndoManager()
    let item: Item

    init() throws {
        context = try .inMemory()
        item = Item(title: "Call Sam", bucket: .action)
        context.insert(item)
        undoManager.groupsByEvent = false
    }

    func attachment(_ name: String) -> TasksCore.Attachment {
        let attachment = TasksCore.Attachment(filename: name, contentType: "public.plain-text", data: Data(name.utf8))
        context.insert(attachment)
        attachment.item = item
        return attachment
    }

    func names() throws -> [String] {
        try context.fetch(FetchDescriptor<TasksCore.Attachment>()).filter { !$0.isDeleted }.map(\.filename).sorted()
    }

    /// Registers what `change` does as one step.
    func step(_ change: () -> Void) {
        undoManager.beginUndoGrouping()
        change()
        undoManager.endUndoGrouping()
    }

    @Test func aDeletedAttachmentComesBackWithUndoAndGoesAgainWithRedo() throws {
        let notes = attachment("Notes.txt")
        try context.save()
        step { #expect(UndoSteps.deleteAttachments([notes], named: "Delete Attachment", in: context, with: undoManager) { try? context.save() }) }
        #expect(try names() == [])
        #expect(undoManager.undoActionName == "Delete Attachment")
        undoManager.undo()
        #expect(try names() == ["Notes.txt"])
        undoManager.redo()
        #expect(try names() == [])
    }

    @Test func anAddedAttachmentGoesWithUndo() throws {
        let added = [attachment("Scan.pdf")]
        try context.save()
        step { UndoSteps.registerAdding(added, named: "Add Attachment", in: context, with: undoManager) { try? context.save() } }
        undoManager.undo()
        #expect(try names() == [])
        undoManager.redo()
        #expect(try names() == ["Scan.pdf"])
    }
}
