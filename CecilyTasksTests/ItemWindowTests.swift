import AppKit
import Testing

@testable import CecilyTasks

/// Items' and events' own windows: one for each, sharing tabs while items open in tabs, and
/// brought back as they were.
@MainActor
@Suite(.serialized)
struct ItemWindowTests {
    @Test func openingAgainBringsTheSameWindowForward() throws {
        let target = WindowTarget.item(UUID())
        ItemWindows.open(target)
        let window = try #require(ItemWindows.window(for: target))
        defer { window.close() }
        ItemWindows.open(target)
        #expect(ItemWindows.window(for: target) === window)
    }

    @Test func aSecondItemOpensAsATabOfTheFirst() throws {
        let tabs = UserDefaults.standard.object(forKey: ItemTabs.key)
        UserDefaults.standard.set(true, forKey: ItemTabs.key)
        defer { UserDefaults.standard.set(tabs, forKey: ItemTabs.key) }
        let first = WindowTarget.item(UUID())
        let second = WindowTarget.item(UUID())
        ItemWindows.open(first)
        ItemWindows.open(second)
        let a = try #require(ItemWindows.window(for: first))
        let b = try #require(ItemWindows.window(for: second))
        defer {
            a.close()
            b.close()
        }
        #expect(a.tabbedWindows?.contains(b) == true)
    }

    @Test func aWindowRemembersWhatItShows() throws {
        let target = WindowTarget.event(UUID())
        ItemWindows.open(target)
        let window = try #require(ItemWindows.window(for: target))
        defer { window.close() }
        let controller = try #require(window.windowController as? ItemWindowController)
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        controller.window(window, willEncodeRestorableState: archiver)
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        unarchiver.requiresSecureCoding = false
        #expect(ItemWindowController.restoredTarget(from: unarchiver) == target)
    }
}
