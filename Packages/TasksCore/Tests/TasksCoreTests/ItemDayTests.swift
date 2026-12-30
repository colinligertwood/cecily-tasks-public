import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct ItemDayTests {
    let item = UUID()
    let day = LocalDate(2026, 11, 10)

    @Test func anItemsDayFromADeviceHasOneID() {
        #expect(ItemDay.id(item: item, day: day, device: "Mac") == ItemDay.id(item: item, day: day, device: "Mac"))
    }

    @Test(arguments: [
        (UUID(), LocalDate(2026, 11, 10), "Mac"),
        (UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, LocalDate(2026, 11, 11), "Mac"),
        (UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, LocalDate(2026, 11, 10), "iPhone"),
    ])
    func anotherItemDayOrDeviceHasAnotherID(other: UUID, on otherDay: LocalDate, from device: String) {
        let first = ItemDay.id(item: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, day: day, device: "Mac")
        #expect(ItemDay.id(item: other, day: otherDay, device: device) != first)
    }

    @Test func eachChangeIsKeptOnceInTheOrderItFirstChanged() {
        let record = ItemDay()
        record.changes = [.notes, .title, .notes]
        record.note(.done)
        record.note(.title)
        #expect(record.changes == [.notes, .title, .done])
    }

    @Test func aChangeThisVersionDoesntKnowIsKept() {
        let record = ItemDay()
        record.changesRaw = ["notes", "somethingNewer"]
        record.note(.done)
        #expect(record.changes == [.notes, .done])
        #expect(record.changesRaw == ["notes", "somethingNewer", "done"])
    }

    @Test func itsDayIsStoredAsADateOnlyField() {
        let record = ItemDay()
        record.localDay = day
        #expect(record.day == day.storedDate)
        #expect(record.localDay == day)
    }

    @Test func itsKeptWhenTheItemIsDeleted() throws {
        let context = try ModelContext.inMemory(seeded: true)
        let receipt = Item(title: "Old receipt", list: .reference)
        let record = ItemDay()
        record.itemID = receipt.id
        record.title = receipt.title
        context.insert(receipt)
        context.insert(record)
        try context.save()
        context.delete(receipt)
        try context.save()
        let kept = try context.fetch(FetchDescriptor<ItemDay>())
        #expect(kept.map(\.title) == ["Old receipt"])
        #expect(kept.map(\.itemID) == [receipt.id])
    }
}
