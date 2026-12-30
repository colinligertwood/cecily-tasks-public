import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Items stored in Waiting or the Trash, or with a kind that doesn't match their list, brought
/// across to the lists they're shown in from their details.
@MainActor
struct BringingAcrossTests {
    static let changed = Date(timeIntervalSince1970: 1_800_000_000)
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    /// An item stored as an older version kept it: in `bucket`, of `kind`.
    func stored(_ title: String, _ bucket: String, kind: String = "action") throws -> Item {
        let item = Item(title: title)
        item.bucketRaw = bucket
        item.kindRaw = kind
        item.modifiedAt = Self.changed
        context.insert(item)
        try context.save()
        return item
    }

    @Test(arguments: ["Sam", nil] as [String?])
    func anItemInWaitingGoesToActionsKeepingWhoItsWaitingFor(person: String?) throws {
        let item = try stored("Quote", "waiting")
        item.waitingOn = person
        try TasksSchema.bringAcross(context)
        #expect(item.bucketRaw == "action" && item.waitingOn == person)
        #expect(item.list == (person == nil ? .action : .waiting))
        #expect(item.modifiedAt == Self.changed)
    }

    @Test(arguments: [("someday", "someday"), ("waiting", "action"), (nil, "inbox")] as [(String?, String)])
    func anItemInTheTrashGoesToTheListItWasTrashedFrom(from: String?, stored list: String) throws {
        let item = try stored("Old broadband offer", "trash")
        item.trashedFromRaw = from
        let trashedAt = Self.changed.addingTimeInterval(-86400)
        item.trashedAt = trashedAt
        try TasksSchema.bringAcross(context)
        #expect(item.bucketRaw == list && item.isTrashed && item.trashedAt == trashedAt && item.trashedFromRaw == from)
    }

    @Test func anItemInTheTrashWithoutADayStaysByWhenItLastChanged() throws {
        let item = try stored("Old broadband offer", "trash")
        try TasksSchema.bringAcross(context)
        #expect(item.bucketRaw == "inbox" && item.trashedAt == Self.changed && item.modifiedAt == Self.changed)
    }

    @Test(arguments: [("reference", "action", "note"), ("action", "note", "action"), ("someday", "note", "action")])
    func theKindFollowsTheList(bucket: String, kind: String, becomes: String) throws {
        let item = try stored("Router", bucket, kind: kind)
        try TasksSchema.bringAcross(context)
        #expect(item.bucketRaw == bucket && item.kindRaw == becomes && item.modifiedAt == Self.changed)
    }

    @Test func seedingBringsItemsAcrossOnceAndLeavesTheRest() throws {
        let waiting = try stored("Quote", "waiting")
        waiting.waitingOn = "Sam"
        let note = try stored("Router", "reference", kind: "note")
        try context.save()
        try TasksSchema.seed(context)
        #expect(waiting.bucketRaw == "action" && note.kindRaw == "note" && !context.hasChanges)
        try TasksSchema.bringAcross(context)
        #expect(!context.hasChanges, "nothing left to bring across")
    }

    @Test func settingTheListWritesTheKind() {
        let item = Item(title: "Router")
        item.bucket = .reference
        #expect(item.kindRaw == "note" && item.kind == .note)
        item.bucket = .action
        #expect(item.kindRaw == "action" && item.kind == .action)
    }
}
