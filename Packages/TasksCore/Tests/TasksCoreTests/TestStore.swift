import Foundation
import SwiftData
import Testing

@testable import TasksCore

extension ModelContext {
    /// A context on a new store in memory, with the built-in contexts and settings when `seeded`.
    static func inMemory(seeded: Bool = false) throws -> ModelContext {
        let context = ModelContext(try TasksSchema.container(at: nil))
        if seeded { try TasksSchema.seed(context) }
        return context
    }

    /// The context named `name`, such as the built-in Calls.
    func context(named name: String) throws -> Context {
        try #require(try fetch(FetchDescriptor<Context>()).first { $0.name == name })
    }

    /// Inserts an area, `order` in the areas' order.
    @discardableResult
    func insertArea(_ name: String, order: Double = 0) -> Area {
        let area = Area(name: name)
        area.sortOrder = order
        insert(area)
        return area
    }

    /// Inserts an item in `list`, with its area, its task and its place in the list.
    @discardableResult
    func insertItem(_ title: String, _ list: Bucket, area: Area? = nil, under parent: Item? = nil, order: Double = 0) -> Item {
        let item = Item(title: title, list: list)
        item.sortOrder = order
        insert(item)
        item.area = area
        item.parent = parent
        return item
    }

    /// Inserts an item in Actions that repeats by `rule`, written as every week, and saves it.
    @MainActor
    func insertRepeating(_ title: String, _ rule: RepeatRule, scheduled: LocalDate? = nil, due: LocalDate? = nil) throws -> Item {
        let item = Item(title: title, list: .action)
        item.scheduledDate = scheduled?.storedDate
        item.dueDate = due?.storedDate
        insert(item)
        item.setRepeat(rule, text: "every week", in: self)
        try save()
        return item
    }

    /// The copy marking `item` done made, if there is one.
    func copy(of item: Item) throws -> Item? {
        let id = item.nextCopyID
        return try fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }
}
