import AppKit
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// What every list page drawn in AppKit does: the window's subtitle, the selection when rows
/// leave, and the empty screen.
@MainActor
struct ListPageTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
    }

    /// `page` in a window taken as the one in front, whatever else is open.
    private func show(_ page: NSViewController) -> NSWindow {
        page.view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        let window = NSWindow(contentRect: page.view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentViewController = page
        InFront.keyWindow = { [weak window] in window }
        window.orderFront(nil)
        return window
    }

    private static func close(_ window: NSWindow) {
        InFront.keyWindow = { NSApp.keyWindow }
        window.orderOut(nil)
    }

    /// Waits up to three seconds for `done`.
    private func wait(for done: () -> Bool) async {
        for _ in 0..<60 where !done() {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private static func emptyPage(in view: NSView) -> EmptyPageView? {
        if let page = view as? EmptyPageView { return page }
        return view.subviews.lazy.compactMap { emptyPage(in: $0) }.first
    }

    @Test func theSubtitleNamesTheAreaTheFiltersAndThePagesOwnWords() {
        let home = Area(name: "Home")
        model.context.insert(home)
        model.save()
        #expect(model.listSubtitle("Next four weeks") == "Next four weeks")
        model.area = home.id
        model.actionsFilter.dueSoon = true
        #expect(model.listSubtitle("Next four weeks", filtered: true) == "Home · due within a week · Next four weeks")
        #expect(model.listSubtitle("Next four weeks") == "Home · Next four weeks")
    }

    @Test func onlyTheListsStillToPlanAreFiltered() {
        #expect(Page.allCases.filter(\.isFiltered) == [.inbox, .actions, .someday])
        let due = Item(title: "Due soon", bucket: .someday)
        due.dueDate = model.today.storedDate
        let later = Item(title: "Later", bucket: .someday)
        model.actionsFilter.dueSoon = true
        let subtasks = model.subtaskRows(standsAlone: false)
        #expect(model.listRows([due, later], subtasks: subtasks, filtered: true).map(\.item.title) == ["Due soon"])
        #expect(model.listRows([due, later], subtasks: subtasks).map(\.item.title) == ["Due soon", "Later"])
    }

    @Test func filingTheSelectedRowSelectsTheOneAfterIt() async {
        let items = (1...3).map { number in
            let item = Item(title: "Item \(number)")
            model.context.insert(item)
            item.createdAt = Date.now.addingTimeInterval(TimeInterval(-number))
            return item
        }
        model.save()
        let window = show(InboxPage(model: model))
        defer { Self.close(window) }
        model.selection = [items[1].id]
        try? await Task.sleep(for: .milliseconds(300))
        model.file([items[1]], ClarifyOutcome(.someday))
        await wait { model.selection == [items[2].id] }
        #expect(model.selection == [items[2].id])
    }

    @Test func theEmptyScreenShowsWhileTheListIsEmpty() async throws {
        let window = show(SomedayPage(model: model))
        defer { Self.close(window) }
        let empty = try #require(Self.emptyPage(in: window.contentView!))
        await wait { !empty.isHidden }
        #expect(!empty.isHidden, "an empty Someday shows its empty screen")
        model.context.insert(Item(title: "Learn the cello", bucket: .someday))
        model.save()
        await wait { empty.isHidden }
        #expect(empty.isHidden, "a Someday with an idea in it doesn't")
    }

    private static func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    @Test func aRowGrowsWhenItGainsADetailAndShrinksWhenItLosesIt() async throws {
        let call = Item(title: "Call the builder")
        model.context.insert(call)
        model.save()
        let window = show(InboxPage(model: model))
        defer { Self.close(window) }
        let table = try #require(Self.table(in: window.contentView!))
        // Row 0 is its day's heading.
        await wait { table.numberOfRows == 2 && table.rect(ofRow: 1).height < RowStyle.rowHeight }
        let alone = table.rect(ofRow: 1).height
        model.edit([call], named: ItemField.energy.undoName) { $0.setEnergy(.low) }
        await wait { table.rect(ofRow: 1).height > alone }
        #expect(table.rect(ofRow: 1).height > alone, "with a detail, the row has a line for it")
        model.edit([call], named: ItemField.energy.undoName) { $0.setEnergy(nil) }
        await wait { table.rect(ofRow: 1).height == alone }
        #expect(table.rect(ofRow: 1).height == alone, "without it, the row is a title alone again")
    }

    @Test func anItemsRowIsItsHeightFromItsFirstLayout() throws {
        model.context.insert(Item(title: "Call the builder"))
        model.save()
        let page = InboxPage(model: model)
        page.view.frame = .zero
        let table = try #require(Self.table(in: page.view))
        #expect(table.numberOfRows == 2, "one day's heading and its item")
        #expect(table.rect(ofRow: 1).height == RowForm.title.layout(nested: false).height, "a title alone, before the table has a width")
    }

    @Test func noRowChangesHeightOnceThePageIsShown() async throws {
        let contexts = try model.context.fetch(FetchDescriptor<Context>())
        for (index, context) in contexts.prefix(3).enumerated() {
            for number in 1...2 {
                let item = Item(title: "Task \(index)-\(number)", bucket: .action)
                model.context.insert(item)
                item.contexts = [context]
                if number == 2 { item.setEnergy(.low) }
            }
        }
        model.save()
        let page = ActionsPage(model: model)
        page.view.frame = .zero
        let table = try #require(Self.table(in: page.view))
        let first = (0..<table.numberOfRows).map { table.rect(ofRow: $0).height }
        let window = show(page)
        defer { Self.close(window) }
        try? await Task.sleep(for: .milliseconds(500))
        let shown = (0..<table.numberOfRows).map { table.rect(ofRow: $0).height }
        #expect(first.count == 9, "three headings with two tasks each")
        #expect(first == shown, "headings and rows are their heights before the table has a width")
    }
}
