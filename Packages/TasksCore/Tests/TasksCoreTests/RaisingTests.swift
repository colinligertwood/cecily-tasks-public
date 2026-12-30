import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct RaisingTests {
    let context: ModelContext
    let today = LocalDate(2026, 11, 9)
    let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
    var afterStart: Date { dayStart.addingTimeInterval(3600) }

    init() throws {
        context = ModelContext(try TasksSchema.container(at: nil))
    }

    func meeting(_ title: String) -> Item {
        let note = Item(title: title, bucket: .reference)
        note.calendarEventID = "series-\(title)"
        context.insert(note)
        return note
    }

    func action(_ title: String, _ bucket: Bucket = .action) -> Item {
        let item = Item(title: title, bucket: bucket)
        context.insert(item)
        return item
    }

    func rows(_ meeting: Item, showsHidden: Bool = false) -> [ToRaiseRow] {
        ToRaise.rows(meeting.raisingsHere ?? [], today: today, doneSince: dayStart, showsHidden: showsHidden)
    }

    func titles(_ meeting: Item) -> [String] { rows(meeting).map(\.item.title) }

    @Test func anItemCanBeRaisedAtSeveralMeetingsAndStaysInItsList() throws {
        let (standUp, oneToOne) = (meeting("Stand-up"), meeting("1:1"))
        let invoice = action("Ask Sam about the invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.add([invoice], at: oneToOne, in: context)
        #expect(titles(standUp) == ["Ask Sam about the invoice"])
        #expect(titles(oneToOne) == ["Ask Sam about the invoice"])
        #expect(invoice.list == .action)
        #expect(invoice.parent == nil)
        #expect(invoice.meetingsToRaiseAt.map(\.title) == ["1:1", "Stand-up"])
    }

    @Test func tickingRaisesItAtThatMeetingOnly() throws {
        let (standUp, oneToOne) = (meeting("Stand-up"), meeting("1:1"))
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.add([invoice], at: oneToOne, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        #expect(rows(standUp).map(\.isRaised) == [true])
        #expect(rows(oneToOne).map(\.isRaised) == [false])
        #expect(invoice.status == .open)
        #expect(invoice.meetingsToRaiseAt.map(\.title) == ["1:1"])
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        #expect(rows(standUp).map(\.isRaised) == [false])
    }

    @Test func tickingSeveralRaisesThemAllUntilEveryOneIsRaised() throws {
        let standUp = meeting("Stand-up")
        let (invoice, budget, other) = (action("Invoice"), action("Budget"), action("Other"))
        _ = Raisings.add([invoice, budget], at: standUp, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        _ = Raisings.toggleRaised([invoice, budget, other], at: standUp, in: context, at: afterStart)
        #expect(rows(standUp).map(\.isRaised) == [true, true])
        #expect(other.raisings?.isEmpty ?? true)
        _ = Raisings.toggleRaised([invoice, budget], at: standUp, in: context, at: afterStart)
        #expect(rows(standUp).map(\.isRaised) == [false, false])
    }

    @Test func heldRowsStayWhileDoneOrRaisedAreHidden() throws {
        let standUp = meeting("Stand-up")
        let (invoice, budget, other) = (action("Invoice"), action("Budget"), action("Other"))
        _ = Raisings.add([invoice, budget, other], at: standUp, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        budget.markDone(at: afterStart)
        let hidingDone = { (held: Set<UUID>) in
            ToRaise.rows(standUp.raisingsHere ?? [], today: self.today, doneSince: .distantFuture, keeping: held).map(\.item.title)
        }
        #expect(hidingDone([]) == ["Other"])
        #expect(hidingDone([invoice.id, budget.id]) == ["Invoice", "Budget", "Other"])
    }

    @Test func aRowShowsRaisedApartFromDone() throws {
        let (standUp, oneToOne) = (meeting("Stand-up"), meeting("1:1"))
        let invoice = action("Invoice")
        let note = action("Budget figures", .reference)
        _ = Raisings.add([invoice, note], at: standUp, in: context)
        _ = Raisings.add([invoice], at: oneToOne, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        #expect(Raisings.isRaised(invoice, at: standUp))
        #expect(!Raisings.isRaised(invoice, at: oneToOne))
        let value = { (item: Item, raised: Bool) in
            RowValue(ItemDetails(item: item, today: self.today), raised: raised, showsHidden: false, narrowedToArea: false)
        }
        let raised = value(invoice, true)
        #expect(raised.raised == true && !raised.isDone && raised.takesDone)
        #expect(!value(note, false).takesDone, "a note's circle can't be ticked, even in To Raise")
        #expect(RowValue(ItemDetails(item: invoice, today: today), showsHidden: false, narrowedToArea: false).raised == nil)
        invoice.markDone(at: afterStart)
        #expect(value(invoice, true).isDone)
        #expect(rows(oneToOne).map(\.item.isDone) == [true], "done at one meeting is done at every one")
    }

    @Test func aTickLeavesTheListAfterTheDay() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: dayStart.addingTimeInterval(-60))
        #expect(rows(standUp).isEmpty)
        #expect(invoice.list == .action)
    }

    @Test func raisingAgainAfterATickPutsItBack() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: dayStart.addingTimeInterval(-60))
        _ = Raisings.add([invoice], at: standUp, in: context)
        #expect(rows(standUp).map(\.isRaised) == [false])
        #expect((standUp.raisingsHere ?? []).count == 1)
    }

    @Test func doneLeavesEveryListAfterTheDay() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        invoice.markDone(at: afterStart)
        #expect(titles(standUp) == ["Invoice"])
        invoice.completedAt = dayStart.addingTimeInterval(-60)
        #expect(titles(standUp).isEmpty)
    }

    @Test func whatIsLeftOutOfTheList() throws {
        let standUp = meeting("Stand-up")
        let trashed = action("Trashed")
        trashed.trashedAt = .now
        let dropped = action("Dropped")
        dropped.status = .dropped
        let someday = action("Someday", .someday)
        let gone = action("Under a trashed task")
        let goneParent = action("Trashed task")
        goneParent.trashedAt = .now
        gone.parent = goneParent
        let hidden = action("Hidden")
        hidden.hideUntil = today.adding(days: 2).storedDate
        let kept = action("Kept")
        _ = Raisings.add([trashed, dropped, someday, gone, hidden, kept], at: standUp, in: context)
        #expect(titles(standUp) == ["Kept"])
        #expect(rows(standUp, showsHidden: true).map(\.item.title) == ["Hidden", "Kept"])
        #expect(ToRaise.stillToRaise(at: standUp, today: today) == 1)
    }

    @Test func aMeetingIsNotRaisedAtItself() throws {
        let standUp = meeting("Stand-up")
        #expect(Raisings.add([standUp], at: standUp, in: context) == nil)
        #expect(Raisings.choices(for: [standUp], in: context).isEmpty)
    }

    @Test func canAddWhileAnyItemIsNotYetToBeRaisedThere() throws {
        let standUp = meeting("Stand-up")
        let (invoice, bins) = (action("Invoice"), action("Bins"))
        #expect(!Raisings.canAdd([standUp], at: standUp))
        #expect(Raisings.canAdd([invoice, standUp], at: standUp))
        _ = Raisings.add([invoice], at: standUp, in: context)
        #expect(!Raisings.canAdd([invoice], at: standUp))
        #expect(Raisings.canAdd([invoice, bins], at: standUp))
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        #expect(Raisings.canAdd([invoice], at: standUp))
    }

    @Test func aLaterStepIsDimmedAndCanBeTicked() throws {
        let standUp = meeting("Stand-up")
        let task = action("Task")
        task.isSequential = true
        let first = action("First")
        first.parent = task
        first.sortOrder = 0
        let second = action("Second")
        second.parent = task
        second.sortOrder = 1
        _ = Raisings.add([second, first], at: standUp, in: context)
        #expect(rows(standUp).map(\.isDimmed) == [true, false])
        #expect(Raisings.toggleRaised(second, at: standUp, in: context, at: afterStart) != nil)
    }

    @Test func undoingATickPutsItBack() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        let undo = try #require(Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart))
        Clarifier.undo(undo.settled(in: context), in: context)
        #expect(rows(standUp).map(\.isRaised) == [false])
    }

    @Test func undoingAnAddTakesItOff() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        let undo = try #require(Raisings.add([invoice], at: standUp, in: context))
        try context.save()
        Clarifier.undo(undo.settled(in: context), in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Raising>()).isEmpty)
        #expect(invoice.status == .open)
    }

    @Test func undoingTakingOffMakesItAgain() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        try context.save()
        let undo = try #require(Raisings.takeOff([invoice], from: standUp, in: context))
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Raising>()).isEmpty)
        Clarifier.undo(undo.settled(in: context), in: context)
        try context.save()
        #expect(titles(standUp) == ["Invoice"])
    }

    @Test func choicesAreOnWhileEveryItemIsStillToBeRaised() throws {
        let standUp = meeting("Stand-up")
        let (a, b) = (action("A"), action("B"))
        _ = Raisings.add([a], at: standUp, in: context)
        #expect(Raisings.choices(for: [a, b], in: context).map(\.isOn) == [false])
        _ = Raisings.toggle(standUp, for: [a, b], in: context)
        #expect(Raisings.choices(for: [a, b], in: context).map(\.isOn) == [true])
        _ = Raisings.toggle(standUp, for: [a, b], in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Raising>()).isEmpty)
    }

    @Test func placingPutsRowsInTheirNewOrder() throws {
        let standUp = meeting("Stand-up")
        let (a, b, c) = (action("A"), action("B"), action("C"))
        _ = Raisings.add([a, b, c], at: standUp, in: context)
        _ = Raisings.place([c], before: a, at: standUp, in: context)
        #expect(titles(standUp) == ["C", "A", "B"])
        let d = action("D")
        _ = Raisings.place([d], before: b, at: standUp, in: context)
        #expect(titles(standUp) == ["C", "A", "D", "B"])
    }

    @Test func deletingAnItemOrAMeetingDeletesItsRaisings() throws {
        let (standUp, oneToOne) = (meeting("Stand-up"), meeting("1:1"))
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.add([invoice], at: oneToOne, in: context)
        try context.save()
        context.delete(oneToOne)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Raising>()).count == 1)
        context.delete(invoice)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Raising>()).isEmpty)
    }

    @Test func rowTagsNameTheMeetingsStillToRaise() throws {
        let (standUp, oneToOne) = (meeting("Stand-up"), meeting("1:1"))
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.add([invoice], at: oneToOne, in: context)
        #expect(ItemDetails(item: invoice, today: today).tags(.raiseAt).map(\.text) == ["1:1", "Stand-up"])
        #expect(ItemDetails(item: invoice, today: today, listMeeting: standUp.id).tags(.raiseAt).map(\.text) == ["1:1"])
        _ = Raisings.toggleRaised(invoice, at: oneToOne, in: context, at: afterStart)
        #expect(ItemDetails(item: invoice, today: today).tags(.raiseAt).map(\.text) == ["Stand-up"])
    }

    @Test func aMeetingsCountIsWhatIsStillToRaise() throws {
        let standUp = meeting("Stand-up")
        let (a, b, c) = (action("A"), action("B"), action("C"))
        _ = Raisings.add([c], at: standUp, in: context)
        _ = Raisings.add([a, b], at: standUp, in: context)
        _ = Raisings.toggleRaised(b, at: standUp, in: context, at: afterStart)
        #expect(AgendaEvents.thingsToRaise(at: standUp, today: today) == 2, "A and C")
    }

    @Test func aHashNamingAMeetingRaisesAndOneNamingATaskPutsUnder() throws {
        let standUp = meeting("Stand-up")
        _ = meeting("Team sync")
        let project = action("Kitchen")
        let step = action("Step")
        step.parent = project
        try context.save()
        let items = Capture.add("Call Sam #stand-up #team-sync #kitchen", source: .quickAdd, today: today, in: context)
        let item = try #require(items.first)
        #expect(item.title == "Call Sam")
        #expect(item.parent?.id == project.id)
        #expect(item.meetingsToRaiseAt.map(\.title) == ["Stand-up", "Team sync"])
        #expect(standUp.raisingsHere?.count == 1)
    }

    @Test func quickEntryRaisesAtTheMeetingChosen() throws {
        let standUp = meeting("Stand-up")
        try TasksSchema.seed(context)
        var details = CaptureDetails.list(.action)
        details.raiseAt = .chosen([standUp.id])
        let item = try #require(Capture.add(entry: "Ask Sam", details: details, source: .quickAdd, today: today, in: context))
        #expect(item.list == .action)
        #expect(item.meetingsToRaiseAt.map(\.id) == [standUp.id])
    }

    @Test func aRepeatsNextCopyIsToBeRaisedAgain() throws {
        let standUp = meeting("Stand-up")
        let item = action("Update Sam")
        item.scheduledDate = today.storedDate
        let repetition = Repetition()
        repetition.rule = RepeatRule(.schedule(Recurrence(.weekly)))
        context.insert(repetition)
        item.repeatRule = repetition
        _ = Raisings.add([item], at: standUp, in: context)
        _ = Raisings.toggleRaised(item, at: standUp, in: context, at: afterStart)
        let copy = try #require(RepeatCopies.makeNext(after: item, closedOn: today, in: context))
        #expect(copy.meetingsToRaiseAt.map(\.id) == [standUp.id])
    }

    @Test func aRaisingExportsAndRestores() throws {
        let standUp = meeting("Stand-up")
        let invoice = action("Invoice")
        _ = Raisings.add([invoice], at: standUp, in: context)
        _ = Raisings.toggleRaised(invoice, at: standUp, in: context, at: afterStart)
        try TasksSchema.seed(context)
        try context.save()
        let folder = FileManager.default.temporaryDirectory.appending(path: "RaisingTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FullExport.write(context, to: folder)
        let other = ModelContext(try TasksSchema.container(at: nil))
        try TasksSchema.seed(other)
        try FullExport.restore(from: folder, into: other)
        let restored = try #require(try other.fetch(FetchDescriptor<Raising>()).first)
        #expect(restored.item?.title == "Invoice")
        #expect(restored.meeting?.title == "Stand-up")
        #expect(restored.raisedAt != nil)
    }
}
