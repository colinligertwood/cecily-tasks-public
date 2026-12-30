import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Opening items and events in windows of their own, going back, and what each window keeps to
/// itself.
@MainActor
struct OpeningTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
    }

    func item(_ title: String, under parent: Item? = nil) -> Item {
        let item = Item(title: title, bucket: .action)
        model.context.insert(item)
        item.parent = parent
        model.save()
        return item
    }

    let event = CalendarEvent(
        id: "standup-0", title: "Standup", start: .now, end: .now.addingTimeInterval(900), isAllDay: false, calendarID: "work", reach: .always,
        in: .current)

    /// What the model opened in windows of their own, in order.
    final class Windows {
        var opened: [WindowTarget] = []
    }

    func watchWindows() -> Windows {
        let windows = Windows()
        model.openWindow = { target in windows.opened.append(target) }
        return windows
    }

    @Test func openingOpensItsWindow() {
        let windows = watchWindows()
        let a = item("A")
        model.open(Opened.item(a.id))
        model.open(Opened.event(event))
        #expect(windows.opened == [.item(a.id), .event(event.selectionID)])
        #expect(model.mainWindow.opened.isEmpty, "the main window keeps its list")
    }

    @Test func openInNewWindowAsksForAWindowOfItsOwn() {
        let windows = watchWindows()
        let a = item("A")
        model.selection = [a.id]
        #expect(model.openableInWindow == .item(a.id))
        model.openInWindow(.item(a.id))
        model.openInWindow(.event(event))
        #expect(windows.opened == [.item(a.id), .event(event.selectionID)])
    }

    @Test func theParentOpensInItsWindow() {
        let windows = watchWindows()
        let task = item("Task")
        let subtask = item("Subtask", under: task)
        model.activeWindow = WindowState(root: .item(subtask.id))
        model.openParent(of: subtask)
        #expect(windows.opened == [.item(task.id)])
    }

    @Test func aWindowKeepsItsOwnItemFirst() {
        let a = item("A")
        let b = item("B")
        let window = WindowState(root: .item(a.id))
        model.activeWindow = window
        #expect(model.openItem == a.id)
        #expect(!model.canGoBack)
        model.back()
        #expect(window.opened == [.item(a.id)])
        model.setOpened([.item(b.id)], in: window)
        #expect(window.opened == [.item(a.id), .item(b.id)])
        #expect(model.mainWindow.opened.isEmpty, "the main window is left as it was")
    }

    @Test func eachWindowHasItsOwnInspectorAndSubtask() {
        let a = item("A")
        let window = WindowState(root: .item(a.id))
        #expect(!model.mainWindow.showsInspector && !window.showsInspector, "windows open with their inspector hidden")
        model.activeWindow = window
        model.showsInspector = true
        model.openSubtasks = [a.id]
        model.activeWindow = model.mainWindow
        #expect(!model.showsInspector)
        #expect(model.openSubtasks.isEmpty)
        model.activeWindow = window
        #expect(model.showsInspector && model.openSubtasks == [a.id])
    }
}
