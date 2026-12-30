import AppKit
import SwiftData
import SwiftUI
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Emptying the Trash while its list is showing leaves the list empty.
@MainActor
struct EmptyTrashTests {
    @Test func emptyingTheTrashWhileItsListShows() async throws {
        let model = try Store.open().get().model
        let task = Item(title: "Old task", bucket: .action)
        model.context.insert(task)
        let subtask = Item(title: "Its step", bucket: .action)
        model.context.insert(subtask)
        subtask.parent = task
        let kept = Item(title: "Kept", bucket: .action)
        model.context.insert(kept)
        for item in [task, subtask] { item.trashedAt = .now }
        model.save()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentViewController = TrashPage(model: model)
        InFront.keyWindow = { [weak window] in window }
        window.orderFront(nil)
        defer {
            InFront.keyWindow = { NSApp.keyWindow }
            window.orderOut(nil)
        }
        func rows(_ expected: Int) async -> Int {
            func tables(_ view: NSView) -> [NSTableView] { ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap(tables) }
            var count = -1
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(50))
                count = tables(window.contentView!).first?.numberOfRows ?? -1
                if count == expected { break }
            }
            return count
        }
        #expect(await rows(2) == 2, "its day's heading and its row")
        model.emptyTrash()
        #expect(await rows(0) == 0)
    }
}
