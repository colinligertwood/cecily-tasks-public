import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// A meeting is a note linked to a calendar series. It's listed in Meetings rather than with the
/// notes, has nothing under it, and has the tasks that came out of it.
@MainActor
struct MeetingsTests {
    let context: ModelContext
    let today = LocalDate(2026, 11, 9)
    static let then = Date(timeIntervalSince1970: 1_000_000)

    init() throws {
        context = try .inMemory(seeded: true)
    }

    func meeting(_ title: String) -> Item {
        let note = Item(title: title, bucket: .reference)
        note.calendarEventID = "series-\(title)"
        context.insert(note)
        return note
    }

    func item(_ title: String, _ bucket: Bucket = .action, under parent: Item? = nil) -> Item {
        let item = Item(title: title, bucket: bucket)
        context.insert(item)
        item.parent = parent
        item.modifiedAt = Self.then
        return item
    }

    @Test func meetingsAreListedApartFromTheNotes() {
        let standUp = meeting("Stand-up")
        let router = item("Wi-Fi and router", .reference)
        let items = [standUp, router]
        let notes = ReferenceList.groups(items, today: today, doneSince: nil).flatMap(\.items)
        let meetings = ReferenceList.groups(items, today: today, doneSince: nil, meetings: true).flatMap(\.items)
        #expect(notes.map(\.title) == ["Wi-Fi and router"])
        #expect(meetings.map(\.title) == ["Stand-up"])
        let counts = ListCounts(items, today: today)
        #expect(counts.reference == 1 && counts.meetings == 1)
    }

    @Test func nothingCanBeMadeOrPutUnderAMeeting() {
        let standUp = meeting("Stand-up")
        let invoice = item("Invoice")
        #expect(!standUp.takesSubItems)
        #expect(!Clarifier.canMake(invoice, aSubItemOf: standUp))
        #expect(NewItemDraft.subtask(of: standUp) == nil)
        #expect(NewRecord.subtask(of: standUp, in: context) == nil)
        invoice.setProject(standUp)
        #expect(invoice.parent == nil)
    }

    @Test func whatsUnderAMeetingComesOutFromUnderItAsTheStoreOpens() throws {
        let standUp = meeting("Stand-up")
        let agenda = item("Agenda", .reference, under: standUp)
        let detail = item("Detail", .reference, under: agenda)
        try NoteTree.settleAll(in: context)
        #expect(agenda.parent == nil && agenda.bucket == .reference)
        #expect(detail.parent?.id == agenda.id)
        #expect(agenda.modifiedAt == Self.then)
    }

    @Test func linkingANoteToAnEventTakesItsSubNotesOutFromUnderIt() throws {
        let note = item("Planning", .reference)
        let agenda = item("Agenda", .reference, under: note)
        let undo = try #require(AgendaEvents.link(note, to: "series-planning", in: context))
        #expect(note.isMeeting)
        #expect(agenda.parent == nil && agenda.bucket == .reference)
        #expect(Clarifier.undo(undo, in: context))
        #expect(note.calendarEventID == nil && agenda.parent?.id == note.id)
    }

    @Test func aTaskFromAMeetingIsATaskInActionsInTheMeetingsArea() throws {
        let area = Area(name: "Work")
        context.insert(area)
        let standUp = meeting("Stand-up")
        standUp.area = area
        let made = try #require(
            NewItemDraft.task(from: standUp).map { draft in
                var draft = draft
                draft.title = "Send the notes"
                return draft
            }?.make(in: context))
        #expect(made.item.fromMeeting?.id == standUp.id && made.item.list == .action && made.item.area?.id == area.id)
        #expect(made.item.parent == nil && standUp.meetingTasks?.map(\.id) == [made.item.id])
        #expect(NewItemDraft.subItem(of: standUp)?.place == .task(fromMeeting: standUp.id))
        #expect(NewItemDraft.task(from: item("Invoice")) == nil)
    }

    @Test func quickEntryMakesATaskFromTheMeetingChosen() throws {
        let standUp = meeting("Stand-up")
        let task = try #require(
            Capture.add(
                entry: "Book the room", details: CaptureDetails(), defaults: .task(from: standUp), source: .quickAdd, today: today, in: context))
        #expect(task.fromMeeting?.id == standUp.id && task.list == .action)
        var asNote = CaptureDetails.task(from: standUp)
        asNote.bucket = .chosen(.reference)
        let note = try #require(Capture.add(entry: "Room codes", details: asNote, source: .quickAdd, today: today, in: context))
        #expect(note.fromMeeting == nil)
    }

    @Test func aTaskFromAMeetingCanBeUnderAnotherTask() {
        let standUp = meeting("Stand-up")
        let project = item("Office move")
        let task = item("Book movers")
        task.setFromMeeting(standUp, at: Self.then)
        task.setProject(project)
        #expect(task.parent?.id == project.id && task.fromMeeting?.id == standUp.id)
    }

    @Test func theFromTagNamesTheMeetingExceptInItsOwnList() {
        let standUp = meeting("Stand-up")
        let task = item("Book movers")
        task.setFromMeeting(standUp)
        #expect(ItemDetails(item: task, today: today).tags(.fromMeeting).map(\.text) == ["Stand-up"])
        #expect(ItemDetails(item: task, today: today, listMeeting: standUp.id).tags(.fromMeeting).isEmpty)
    }

    @Test func aRepeatsNextCopyIsFromTheSameMeeting() throws {
        let standUp = meeting("Stand-up")
        let task = item("Send the minutes")
        task.setFromMeeting(standUp)
        task.scheduledDate = today.storedDate
        let repetition = Repetition()
        repetition.rule = RepeatRule(.schedule(Recurrence(.weekly)))
        context.insert(repetition)
        task.repeatRule = repetition
        let copy = try #require(RepeatCopies.makeNext(after: task, closedOn: today, in: context))
        #expect(copy.fromMeeting?.id == standUp.id)
    }

    @Test func deletingAMeetingKeepsItsTasks() throws {
        let standUp = meeting("Stand-up")
        let task = item("Book movers")
        task.setFromMeeting(standUp)
        try context.save()
        context.delete(standUp)
        try context.save()
        #expect(task.fromMeeting == nil && !task.isDeleted)
    }
}
