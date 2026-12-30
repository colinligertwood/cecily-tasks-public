import AppKit
import SwiftUI

/// The apps chosen in Settings to open web and email links, and opening links with them. A kind
/// of link with no app chosen, or whose app is no longer installed, opens in the Mac's default
/// app for it, as does any other link.
enum LinkApps {
    enum Kind: String, CaseIterable, Identifiable {
        case web
        case email

        var id: Self { self }

        /// The key in the app's defaults that holds the chosen app's bundle identifier.
        var key: String { "link-app-\(rawValue)" }

        var label: String {
            switch self {
            case .web: "Web Browser"
            case .email: "Email"
            }
        }

        /// A link of this kind, to ask which apps open it.
        var sample: URL {
            switch self {
            case .web: URL(string: "https://example.com")!
            case .email: URL(string: "mailto:someone@example.com")!
            }
        }

        init?(_ url: URL) {
            switch url.scheme?.lowercased() {
            case "http", "https": self = .web
            case "mailto": self = .email
            default: return nil
            }
        }
    }

    /// An installed app that opens a kind of link.
    struct LinkApp: Identifiable, Hashable {
        let bundleID: String
        let url: URL
        let name: String

        var id: String { bundleID }

        init?(url: URL) {
            guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
            self.bundleID = bundleID
            self.url = url
            name =
                bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
        }

        /// The app's icon, at the size of a menu's.
        var icon: NSImage {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            return icon
        }
    }

    /// The apps that open `kind`'s links, once each, by name, without this one.
    static func apps(for kind: Kind) -> [LinkApp] {
        var found: [String: LinkApp] = [:]
        let preferred = NSWorkspace.shared.urlForApplication(toOpen: kind.sample)
        for url in NSWorkspace.shared.urlsForApplications(toOpen: kind.sample) {
            guard let app = LinkApp(url: url), app.bundleID != Bundle.main.bundleIdentifier else { continue }
            if found[app.bundleID] == nil || url == preferred { found[app.bundleID] = app }
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The Mac's default app for `kind`'s links.
    static func systemDefault(for kind: Kind) -> LinkApp? {
        NSWorkspace.shared.urlForApplication(toOpen: kind.sample).flatMap(LinkApp.init(url:))
    }

    /// Where the app chosen for `kind` is installed, or nil when none is chosen or it isn't.
    static func chosen(for kind: Kind, in defaults: UserDefaults = .standard) -> URL? {
        guard let bundleID = defaults.string(forKey: kind.key), !bundleID.isEmpty else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    /// Opens `url` in the app chosen for its kind, or else in the Mac's default app for it.
    static func open(_ url: URL) {
        if let kind = Kind(url), let app = chosen(for: kind) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens links in the apps chosen for them, for SwiftUI's `Link`.
    static let openAction = OpenURLAction { url in
        open(url)
        return .handled
    }
}
