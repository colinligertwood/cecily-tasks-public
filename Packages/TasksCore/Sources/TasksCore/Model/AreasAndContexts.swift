import Foundation
import SwiftData

// Changes to areas and contexts, from Settings. Each setter changes `modifiedAt` only when the
// value changes.

extension Area {
    public func setName(_ name: String, at now: Date = .now) {
        guard name != self.name else { return }
        self.name = name
        modifiedAt = now
    }

    /// Numbers `areas` in their order, setting `modifiedAt` on those whose place changes.
    public static func putInOrder(_ areas: [Area], at now: Date = .now) {
        for (index, area) in areas.enumerated() where area.sortOrder != Double(index) {
            area.sortOrder = Double(index)
            area.modifiedAt = now
        }
    }

    /// Deletes the area. Its projects and items stay, with no area.
    public func delete(at now: Date = .now) {
        for item in items ?? [] {
            item.area = nil
            item.modifiedAt = now
        }
        modelContext?.delete(self)
    }
}

extension Context {
    public func setName(_ name: String, at now: Date = .now) {
        guard name != self.name else { return }
        self.name = name
        modifiedAt = now
    }

    /// Hides the context from the menus and Actions' groups, or shows it again.
    public func setHidden(_ isHidden: Bool, at now: Date = .now) {
        guard isHidden != self.isHidden else { return }
        self.isHidden = isHidden
        modifiedAt = now
    }

    /// Numbers `contexts` in their order, setting `modifiedAt` on those whose place changes.
    public static func putInOrder(_ contexts: [Context], at now: Date = .now) {
        for (index, context) in contexts.enumerated() where context.sortOrder != Double(index) {
            context.sortOrder = Double(index)
            context.modifiedAt = now
        }
    }

    /// Deletes a context that isn't built in, taking it off its items. Built-in contexts are
    /// hidden instead, and stay as they are.
    public func delete(at now: Date = .now) {
        guard !isBuiltIn else { return }
        for item in items ?? [] {
            item.contexts = (item.contexts ?? []).filter { $0.id != id }
            item.modifiedAt = now
        }
        modelContext?.delete(self)
    }
}

extension NewRecord {
    /// Puts `items` in the area named `name`: the one with that name, in any case, or a new one
    /// after the others. The undo puts the items back and deletes an area that was made. Nil for a
    /// blank name or no items.
    @MainActor
    public static func area(named name: String, for items: [Item], in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        guard let first = items.first, let name = trimmed(name) else { return nil }
        let before = Clarifier.Undo(items, title: first.title)
        let existing = try? context.fetch(FetchDescriptor<Area>()).first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        guard let area = existing ?? area(named: name, in: context) else { return nil }
        for item in items { item.setArea(area, at: now) }
        return Clarifier.Undo(before: before.before, made: existing == nil ? [area.recordID] : [], title: first.title)
    }

    /// Gives `items` the context named `name`: the one with that name, in any case, shown if it was
    /// hidden, or a new one after the others. The undo puts them back and deletes a context that
    /// was made. Nil for a blank name or no items.
    @MainActor
    public static func context(named name: String, for items: [Item], in context: ModelContext, at now: Date = .now) -> Clarifier.Undo? {
        guard let first = items.first, let name = trimmed(name) else { return nil }
        let existing = try? context.fetch(FetchDescriptor<Context>()).first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        let before = Clarifier.Undo(items + [existing].compactMap { $0 }, title: first.title)
        guard let given = existing ?? self.context(named: name, in: context) else { return nil }
        given.setHidden(false, at: now)
        for item in items { item.setContext(given, true, at: now) }
        return Clarifier.Undo(before: before.before, made: existing == nil ? [given.recordID] : [], title: first.title)
    }
}
