import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What's under a note in Reference is a note: sub-notes, never subtasks.
@MainActor
struct NoteTreeTests {
    let context: ModelContext
    static let today = LocalDate(2026, 11, 14)

    init() throws {
        context = try .inMemory()
    }

    func item(_ title: String, _ list: Bucket, under parent: Item? = nil, status: ItemStatus = .open) -> Item {
        let item = Item(title: title, list: list)
        context.insert(item)
        item.parent = parent
        item.status = status
        return item
    }

    /// A task in Actions, with an open subtask that has one of its own, and one done.
    func task() -> (task: Item, open: Item, inner: Item, done: Item) {
        let task = item("Kitchen", .action)
        let open = item("Measure", .action, under: task)
        return (task, open, item("Walls", .action, under: open), item("Pick tiles", .action, under: task, status: .done))
    }

    /// A note in Reference with a sub-note that has one of its own.
    func note() -> (note: Item, sub: Item, inner: Item) {
        let note = item("Boiler", .reference)
        let sub = item("Manual", .reference, under: note)
        return (note, sub, item("Fault codes", .reference, under: sub))
    }

    @Test func aTaskPutUnderANoteBecomesNotesAndItsDoneSubtasksComeOut() throws {
        let (task, open, inner, done) = task()
        let meeting = item("1:1 with Noor", .reference)
        task.setProject(meeting)
        #expect([task, open, inner].allSatisfy { $0.list == .reference && $0.kind == .note })
        #expect(open.parent === task && inner.parent === open)
        #expect(done.parent == nil && done.list == .action && done.status == .done)
    }

    @Test func aTaskFiledInReferenceTakesItsOpenSubtasksWithItAndUndoPutsThemBack() throws {
        let (task, open, inner, done) = task()
        try context.save()
        let undos = Clarifier.move([task], to: .reference, today: Self.today)
        #expect([task, open, inner].allSatisfy { $0.list == .reference })
        #expect(done.parent == nil)
        try context.save()
        for undo in undos { Clarifier.undo(undo, in: context) }
        #expect([task, open, inner, done].allSatisfy { $0.list == .action })
        #expect(done.parent === task && done.status == .done)
    }

    @Test(arguments: [Bucket.action, .someday, .inbox])
    func aNoteMovedOutOfReferenceTakesItsSubNotesWithIt(_ list: Bucket) throws {
        let (note, sub, inner) = note()
        try context.save()
        let steps = try #require(MoveSteps.steps(for: note, to: .list(list), today: Self.today, doneSince: nil))
        let undos = MoveSteps.make(steps, to: note, today: Self.today).undos
        #expect([note, sub, inner].allSatisfy { $0.list == list })
        #expect(sub.parent === note && inner.parent === sub)
        try context.save()
        for undo in undos.reversed() { Clarifier.undo(undo, in: context) }
        #expect([note, sub, inner].allSatisfy { $0.list == .reference })
    }

    @Test func aNoteWithSubNotesCanWaitForSomeone() throws {
        let (note, sub, _) = note()
        #expect(note.canWait)
        let steps = try #require(MoveSteps.steps(for: note, to: .list(.waiting), today: Self.today, doneSince: nil))
        _ = MoveSteps.make(steps, to: note, today: Self.today, waitingFor: "Sam")
        #expect(note.list == .waiting && sub.list == .action && sub.parent === note)
    }

    @Test func aSubNoteMovedOutByItselfComesOutFromUnderItsNote() throws {
        let (note, sub, inner) = note()
        _ = Clarifier.move([sub], to: .action, today: Self.today)
        #expect(sub.parent == nil && sub.list == .action && inner.list == .action && inner.parent === sub)
        #expect(note.list == .reference && (note.children ?? []).isEmpty)
    }

    @Test func aNoteUnderATaskInActionsStaysANote() throws {
        let (task, _, _, _) = task()
        let plan = item("Floor plan", .reference)
        plan.setProject(task)
        #expect(plan.list == .reference && plan.parent === task)
        _ = Clarifier.move([task], to: .someday, today: Self.today)
        #expect(plan.list == .reference, "kept for the task wherever it goes")
    }

    @Test func aNewSubtaskOfANoteIsANote() throws {
        let (note, _, _) = note()
        let made = try #require(NewRecord.subtask(of: note, in: context))
        #expect(made.list == .reference && made.kind == .note)
        #expect(CaptureDetails.subtask(of: note).bucket == .chosen(.reference))
    }

    @Test func openingTheStoreMakesOpenSubtasksOfNotesIntoNotesAndTakesOutDoneOnes() throws {
        let meeting = item("1:1 with Noor", .reference)
        let open = item("Training budget", .action, under: meeting)
        let under = item("Ask finance", .action, under: open)
        let done = item("On-call rota", .action, under: meeting, status: .done)
        let dropped = item("Offsite", .action, under: meeting, status: .dropped)
        let trashed = item("Old idea", .action, under: meeting)
        trashed.trashedAt = .now
        let kept = Date(timeIntervalSince1970: 1_000_000)
        for item in [open, under, done, dropped, trashed] { item.modifiedAt = kept }
        try context.save()

        try TasksSchema.seed(context)
        #expect([open, under].allSatisfy { $0.list == .reference && $0.parent != nil })
        #expect(trashed.isTrashed && trashed.bucket == .reference && trashed.parent === meeting)
        #expect(done.parent == nil && done.list == .action && dropped.parent == nil && dropped.status == .dropped)
        #expect([open, under, done, dropped, trashed].allSatisfy { $0.modifiedAt == kept }, "every device works out the same")
    }

    @Test(arguments: [(1, "1", "1 note"), (3, "3", "3 notes")])
    func aNoteCountsItsSubNotes(_ count: Int, _ text: String, _ spoken: String) {
        let (note, _, _) = note()
        for index in 1..<count { _ = item("Note \(index)", .reference, under: note) }
        let tag = ItemDetails(item: note, today: Self.today).subtasks
        #expect(tag?.text == text && tag?.spoken == spoken && tag?.symbol == "doc.on.doc")
    }

    @Test func aNoteHasNoOpenSubtasksToCopyAndExportsItsSubNotesAsBullets() {
        let (note, _, _) = note()
        #expect(MarkdownExport.openSubtasks(of: note).isEmpty)
        let (task, _, _, _) = task()
        #expect(MarkdownExport.openSubtasks(of: task) == "- [ ] Measure\n  - [ ] Walls")
    }
}
