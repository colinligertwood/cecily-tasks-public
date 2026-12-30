import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What SwiftData's change history holds about the store's saves: when each was made, by whom,
/// and which properties of which records it changed.
@MainActor
struct ChangeHistoryTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try TasksSchema.container(at: nil)
        context = ModelContext(container)
        try TasksSchema.seed(context)
    }

    private func history(in container: ModelContainer? = nil) throws -> [DefaultHistoryTransaction] {
        try ModelContext(container ?? self.container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
    }

    /// The properties of `Model` records the last save changed.
    private func lastUpdate<Model: PersistentModel>(of type: Model.Type) throws -> [AnyKeyPath] {
        let last = try #require(try history().last)
        return last.changes.flatMap { change -> [AnyKeyPath] in
            guard case .update(let update) = change, let updated = update as? DefaultHistoryUpdate<Model> else { return [] }
            return updated.updatedAttributes.map { $0 as AnyKeyPath }
        }
    }

    private func saved(_ title: String) throws -> Item {
        let item = Item(title: title, bucket: .action)
        context.insert(item)
        try context.save()
        return item
    }

    @Test func aSaveHasTheTimeItWasMade() throws {
        let before = Date.now
        _ = try saved("Call the dentist")
        let after = Date.now
        let saved = try #require(try history().last)
        #expect(saved.timestamp >= before.addingTimeInterval(-1) && saved.timestamp <= after.addingTimeInterval(1))
    }

    @Test func anInsertIsAChangeOfItsOwn() throws {
        let item = try saved("Call the dentist")
        let last = try #require(try history().last)
        let inserted = last.changes.compactMap { change -> PersistentIdentifier? in
            guard case .insert(let insert) = change else { return nil }
            return insert.changedPersistentIdentifier
        }
        #expect(inserted == [item.persistentModelID])
    }

    @Test func anUpdateNamesTheChangedPropertiesOnly() throws {
        let item = try saved("Call the dentist")
        item.title = "Call the dentist about Thursday"
        item.body = "Ask about the earlier time."
        try context.save()
        let changed = try lastUpdate(of: Item.self)
        #expect(Set(changed) == [\Item.title as AnyKeyPath, \Item.body as AnyKeyPath])
    }

    @Test func aRelationshipIsNamedWhenItChanges() throws {
        let item = try saved("Book the car in")
        let area = Area(name: "Home")
        context.insert(area)
        item.area = area
        try context.save()
        #expect(try lastUpdate(of: Item.self).contains(\Item.area as AnyKeyPath))
    }

    @Test func aContextGivenIsNamed() throws {
        let calls = try context.context(named: "Calls")
        let item = try saved("Ring the bank")
        item.contexts = [calls]
        try context.save()
        #expect(try lastUpdate(of: Item.self) == [\Item.contexts as AnyKeyPath])
    }

    /// The items the last save updated, by title, with the properties it changed.
    private func lastItemUpdates() throws -> [String: Set<AnyKeyPath>] {
        let last = try #require(try history().last)
        var updates: [String: Set<AnyKeyPath>] = [:]
        for change in last.changes {
            guard case .update(let update) = change, let updated = update as? DefaultHistoryUpdate<Item> else { continue }
            let item = try #require(context.model(for: updated.changedPersistentIdentifier) as? Item)
            updates[item.title] = Set(updated.updatedAttributes.map { $0 as AnyKeyPath })
        }
        return updates
    }

    @Test func aSubtaskPutUnderATaskChangesTheTaskToo() throws {
        let task = try saved("Move house")
        let step = try saved("Book the van")
        step.parent = task
        try context.save()
        #expect(try lastItemUpdates() == ["Book the van": [\Item.parent], "Move house": [\Item.children]])
    }

    @Test func settingTheSameValueSavesNoChange() throws {
        let item = try saved("Water the plants")
        let count = try history().count
        item.title = "Water the plants"
        try context.save()
        #expect(try history().count == count)
    }

    @Test func aRaisingsTickIsNamed() throws {
        let meeting = Item(title: "Team meeting", bucket: .reference)
        let item = Item(title: "Holiday dates", bucket: .action)
        let raising = Raising()
        for model in [meeting, item] as [any PersistentModel] { context.insert(model) }
        context.insert(raising)
        raising.item = item
        raising.meeting = meeting
        try context.save()
        raising.raisedAt = .now
        try context.save()
        #expect(try lastUpdate(of: Raising.self) == [\Raising.raisedAt as AnyKeyPath])
    }

    @Test func aDeletedItemKeepsItsID() throws {
        let item = try saved("Old receipt")
        let id = item.id
        context.delete(item)
        try context.save()
        let last = try #require(try history().last)
        let kept = last.changes.compactMap { change -> UUID? in
            guard case .delete(let delete) = change, let deleted = delete as? DefaultHistoryDelete<Item> else { return nil }
            return deleted.tombstone[\Item.id] as? UUID
        }
        #expect(kept == [id])
    }

    @Test func aSaveCarriesItsContextsAuthor() throws {
        _ = try saved("Mine")
        let other = ModelContext(container)
        other.author = TasksSync.author
        other.insert(Item(title: "From another device"))
        try other.save()
        #expect(try history().suffix(2).map(\.author) == [nil, TasksSync.author])
    }

    @Test func historyIsKeptWhenTheStoreOpensAgain() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Tasks.store")

        var before: [Date] = []
        do {
            let first = try TasksSchema.container(at: url)
            let writing = ModelContext(first)
            let item = Item(title: "Renew passport", bucket: .action)
            writing.insert(item)
            try writing.save()
            item.body = "Photos first."
            try writing.save()
            before = try history(in: first).map(\.timestamp)
        }

        let reopened = try TasksSchema.container(at: url)
        let after = try history(in: reopened)
        #expect(after.map(\.timestamp) == before)
        let updated = after.last?.changes.compactMap { change -> [AnyKeyPath]? in
            guard case .update(let update) = change, let item = update as? DefaultHistoryUpdate<Item> else { return nil }
            return item.updatedAttributes.map { $0 as AnyKeyPath }
        }
        #expect(updated == [[\Item.body as AnyKeyPath]])
    }
}
