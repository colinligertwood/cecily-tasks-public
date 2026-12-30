import AppKit
import SwiftData
import SwiftUI
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// How many times Agenda's rows are drawn when one item changes: only that item's row, once.
@MainActor
struct RedrawTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
    }

    /// Waits until the rows have stopped drawing for a quarter of a second, or three seconds pass.
    private func settle() async {
        var quiet = 0
        var last = TableRowCell.renders
        for _ in 0..<60 where quiet < 5 {
            try? await Task.sleep(for: .milliseconds(50))
            quiet = TableRowCell.renders == last ? quiet + 1 : 0
            last = TableRowCell.renders
        }
    }

    /// Agenda with five items scheduled today, in a window taken as the one in front, whatever
    /// else is open; returns them.
    private func showAgenda() async -> ([Item], NSWindow) {
        let items = (1...5).map { number in
            let item = Item(title: "Item \(number)", bucket: .action)
            model.context.insert(item)
            item.setDay(model.today, for: .scheduled)
            return item
        }
        model.save()
        let page = AgendaPage(model: model)
        page.view.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let window = NSWindow(contentRect: page.view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentViewController = page
        InFront.keyWindow = { [weak window] in window }
        window.orderFront(nil)
        await settle()
        return (items, window)
    }

    /// Takes `window` away, and the app's key window back as the one in front.
    private static func close(_ window: NSWindow) {
        InFront.keyWindow = { NSApp.keyWindow }
        window.orderOut(nil)
    }

    @Test func anEditRedrawsOnlyItsRowOnce() async {
        let (items, window) = await showAgenda()
        defer { Self.close(window) }
        TableRowCell.renders = 0
        model.edit([items[2]], named: ItemField.promisedTo.undoName) { $0.setPromisedTo(["Sam"]) }
        await settle()
        let unselected = TableRowCell.renders
        model.selection = [items[3].id]
        await settle()
        TableRowCell.renders = 0
        model.edit([items[3]], named: ItemField.promisedTo.undoName) { $0.setPromisedTo(["Alex"]) }
        await settle()
        let selected = TableRowCell.renders
        #expect(unselected == 1)
        #expect(selected == 1)
    }

    @Test func aListBehindAnotherWindowWaitsAndCatchesUpOnce() async {
        let (items, window) = await showAgenda()
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        defer {
            InFront.keyWindow = { NSApp.keyWindow }
            window.orderOut(nil)
        }
        InFront.keyWindow = { other }
        TableRowCell.renders = 0
        let given = FeedCounts.given
        model.edit([items[1]], named: ItemField.promisedTo.undoName) { $0.setPromisedTo(["Sam"]) }
        await settle()
        #expect(TableRowCell.renders == 0, "nothing draws behind another window")
        #expect(FeedCounts.given == given, "Agenda isn't worked out again behind another window")
        InFront.keyWindow = { window }
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        await settle()
        #expect(TableRowCell.renders == 1, "it catches up with the one changed row")
        #expect(FeedCounts.given == given + 1, "Agenda is worked out again once")
    }

    @Test func aListBehindQuickEntryKeepsUp() async {
        let (items, window) = await showAgenda()
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        defer {
            InFront.keyWindow = { NSApp.keyWindow }
            window.orderOut(nil)
        }
        InFront.keyWindow = { panel }
        TableRowCell.renders = 0
        model.edit([items[1]], named: ItemField.promisedTo.undoName) { $0.setPromisedTo(["Sam"]) }
        await settle()
        #expect(TableRowCell.renders == 1, "the changed row draws at once")
    }

    @Test func aRowHeldByItsEditorCatchesUpOnceItCloses() async throws {
        let (items, window) = await showAgenda()
        defer { Self.close(window) }
        let table = try #require(Self.table(in: window.contentView))
        table.editing = NSPopover()
        TableRowCell.renders = 0
        model.edit([items[1]], named: ItemField.promisedTo.undoName) { $0.setPromisedTo(["Sam"]) }
        await settle()
        #expect(TableRowCell.renders == 0, "nothing draws while a row's editor is open")
        table.editing = nil
        (table.delegate as? ItemTableController)?.catchUp()
        await settle()
        #expect(TableRowCell.renders == 1, "it catches up with the one changed row")
    }

    @Test func aRowsEditorTakesThePlaceOfAnotherAndClosesWhenItsTagIsClickedAgain() async throws {
        let (items, window) = await showAgenda()
        defer { Self.close(window) }
        let table = try #require(Self.table(in: window.contentView))
        table.edit(.due, of: items[0], at: table, model: model)
        let first = try #require(table.editing)
        table.edit(.due, of: items[1], at: table, model: model)
        let second = try #require(table.editing)
        #expect(first !== second)
        for _ in 0..<40 where first.isShown { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!first.isShown, "the first editor closes")
        #expect(table.editing === second, "the table holds while the second is open")
        table.edit(.due, of: items[1], at: table, model: model)
        #expect(table.editing === second, "no other editor opens")
        for _ in 0..<40 where table.editing != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!second.isShown && table.editing == nil, "the table stops holding once its editor has closed")
    }

    @Test func aKeyEditsADetailOfEverySelectedRowOnTheFirst() async throws {
        let (items, window) = await showAgenda()
        defer { Self.close(window) }
        let table = try #require(Self.table(in: window.contentView))
        model.selection = Set(items[1...2].map(\.id))
        await settle()
        model.edit(.field(.followUp))
        let editor = try #require(table.editing)
        #expect(table.edited?.items == model.selection && table.edited?.request == .field(.followUp))
        model.edit(.field(.followUp))
        for _ in 0..<40 where table.editing != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!editor.isShown && table.editing == nil, "the key closes it again")
        model.selection = [items[0].id]
        await settle()
        model.edit(.title)
        #expect(table.edited?.items == [items[0].id] && table.edited?.request == .title)
        table.editing?.close()
    }

    @Test func aDetailChosenFromAListOpensInOneDialogOnTheWindow() async throws {
        let (items, window) = await showAgenda()
        defer { Self.close(window) }
        let table = try #require(Self.table(in: window.contentView))
        model.selection = [items[0].id]
        await settle()
        model.edit(.field(.timeEstimate))
        let sheet = try #require(window.attachedSheet)
        #expect(table.editing == nil)
        model.edit(.list)
        #expect(window.attachedSheet === sheet && window.sheets.count == 1, "no second dialog opens")
        window.endSheet(sheet)
    }

    private static func table(in view: NSView?) -> ItemTableView? {
        guard let view else { return nil }
        if let table = view as? ItemTableView { return table }
        return view.subviews.lazy.compactMap { table(in: $0) }.first
    }
}
