import AppKit
import CecilyKit
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// How the list column shares a widening window with the sidebar, on a page with a strip.
@MainActor
struct ColumnWidthTests {
    private static func views<View: NSView>(_ kind: View.Type, in view: NSView) -> [View] {
        ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
    }

    @Test(arguments: [Page.inbox, .someday])
    func theListTakesTheRoomAndItsStripFillsIt(page: Page) async throws {
        let model = try Store.open().get().model
        model.go(to: page)
        let side = NSViewController()
        side.view = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 600))
        let sidebar = NSSplitViewItem(sidebarWithViewController: side)
        sidebar.minimumThickness = 200
        let column = ListColumn(model: model)
        let split = NSSplitViewController()
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(NSSplitViewItem(viewController: column))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentViewController = split
        window.setContentSize(NSSize(width: 900, height: 700))
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        try? await Task.sleep(for: .milliseconds(300))
        window.setContentSize(NSSize(width: 1600, height: 700))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(side.view.frame.width == 220, "the sidebar keeps its width")
        #expect(column.view.frame.width > 1300, "the list takes the room")
        let strip = try #require(Self.views(StripView.self, in: column.view).first)
        let content = try #require(strip.subviews.first { !($0 is NSBox) })
        #expect(content.frame.width == column.view.frame.width, "the strip's content is as wide as the page")
        let table = try #require(Self.views(ItemTableView.self, in: column.view).first)
        #expect(table.frame.width > 1300, "the list fills the page")
    }
}
