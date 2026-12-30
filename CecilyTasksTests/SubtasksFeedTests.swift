import AppKit
import SwiftData
import SwiftUI
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// An open task's subtasks come from the store, and follow it as subtasks are added.
@MainActor
struct SubtasksFeedTests {
    @Test func aTasksSubtasksAreShownAndFollowTheStore() async throws {
        let model = try Store.open().get().model
        let task = Item(title: "Kitchen refit", bucket: .action)
        model.context.insert(task)
        for title in ["Order tiles", "Book plumber"] {
            let subtask = Item(title: title, bucket: .action)
            model.context.insert(subtask)
            subtask.parent = task
        }
        model.save()
        let view = SubtasksSection(task: task, maxHeight: 400).environment(model).environment(WindowState(root: .item(task.id)))
            .modelContainer(model.container)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: view)
        InFront.keyWindow = { [weak window] in window }
        window.orderFront(nil)
        defer {
            InFront.keyWindow = { NSApp.keyWindow }
            window.orderOut(nil)
        }
        /// The table's rows once it has `expected` of them, or after three seconds.
        func rows(_ expected: Int) async -> Int {
            func tables(_ view: NSView) -> [NSTableView] { ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap(tables) }
            var count = 0
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(50))
                count = tables(window.contentView!).first?.numberOfRows ?? 0
                if count == expected { break }
            }
            return count
        }
        #expect(await rows(2) == 2)
        let more = Item(title: "Paint the walls", bucket: .action)
        model.context.insert(more)
        more.parent = task
        model.save()
        #expect(await rows(3) == 3)
    }
}
