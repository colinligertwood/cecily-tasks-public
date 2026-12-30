import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Registers the decisions' undos with the undo manager, as one step named `name`, once the
    /// decisions are made. Undoing it registers the redo.
    func register(_ undos: [Clarifier.Undo], named name: String) {
        guard let undoManager else { return }
        UndoSteps.register(undos, named: name, in: context, with: undoManager) { [weak self] in self?.save() }
    }

    /// Registers `undo`, the change's own way back, as one step named `name`, for a change that
    /// records' snapshots can't put back (`UndoSteps.register(named:with:undo:)`).
    func register(named name: String, undo: @escaping @MainActor () -> Void) {
        guard let undoManager else { return }
        UndoSteps.register(named: name, with: undoManager, undo: undo)
    }

    /// Makes every step that `change` registers one step named `name`, and gives back what
    /// `change` does.
    func grouping<Result>(named name: String, _ change: () -> Result) -> Result {
        UndoSteps.grouping(named: name, with: undoManager, change)
    }

    /// Makes a change to items' details, with one of their setters, and saves it, as one step
    /// named `name` that can be undone, holding their rows where they show while they're selected
    /// (`hold(_:)`). Items the change leaves as they were aren't part of it.
    func edit(_ items: [Item], named name: String, _ change: (Item) -> Void) {
        hold(items)
        apply(items, named: name, change)
    }

    /// Makes a change to items, with one of their setters, and saves it, as one step named `name`
    /// that can be undone. Items the change leaves as they were aren't part of it.
    func apply(_ items: [Item], named name: String, _ change: (Item) -> Void) {
        let undos = items.map { item in (item, item.modifiedAt, Clarifier.Undo([item], title: item.title)) }
        items.forEach(change)
        save()
        register(undos.filter { $0.0.modifiedAt != $0.1 }.map(\.2), named: name)
    }

    /// Gives `items` the area or context named `name`, made if there's none by that name, as one
    /// step that can be undone.
    func give(_ field: ItemField, named name: String, to items: [Item]) {
        if field == .waitingFor {
            edit(items, named: field.undoName) { $0.setWaitingFor(name) }
            return
        }
        if field == .promisedTo {
            edit(items, named: field.undoName) { $0.setPromisedTo(name, true) }
            return
        }
        let undo =
            switch field {
            case .area: NewRecord.area(named: name, for: items, in: context)
            case .contexts: NewRecord.context(named: name, for: items, in: context)
            default: nil as Clarifier.Undo?
            }
        guard let undo else { return }
        hold(items)
        save()
        register([undo], named: field.undoName)
    }
}
