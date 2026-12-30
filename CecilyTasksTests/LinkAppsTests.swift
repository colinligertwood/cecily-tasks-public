import Foundation
import Testing

@testable import CecilyTasks

/// Which links have an app chosen in Settings, and which app that is.
@MainActor
struct LinkAppsTests {
    @Test(arguments: [
        ("https://example.com/page", LinkApps.Kind?.some(.web)),
        ("HTTP://example.com", .web),
        ("mailto:someone@example.com", .email),
        ("tel:+15555550100", nil),
        ("cecily-tasks://item/1", nil),
    ])
    func aLinksKindIsItsScheme(address: String, kind: LinkApps.Kind?) throws {
        #expect(LinkApps.Kind(try #require(URL(string: address))) == kind)
    }

    /// Each case is the bundle ID saved for web links, if any, and the app chosen for them.
    @Test(arguments: [
        (String?.none, String?.none), ("com.example.not-installed", nil), ("com.apple.Safari", "Safari.app"),
    ])
    func anAppIsChosenOnlyOnceItsSavedAndInstalled(saved: String?, chosen: String?) throws {
        let suite = "LinkAppsTests.\(saved ?? "none")"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        if let saved { defaults.set(saved, forKey: LinkApps.Kind.web.key) }
        #expect(LinkApps.chosen(for: .web, in: defaults)?.lastPathComponent == chosen)
    }
}
