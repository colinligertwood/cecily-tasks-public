import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore
import UserNotifications

/// The app's store, and what works with it.
struct Store {
    let model: AppModel
    /// Where the store and sync's state are kept.
    let folder: URL
    let history: HistoryRecording
    /// Keeps the store's search index current, beside the store or in memory with it.
    let searchIndexing: SearchIndexing?

    /// The person's own store in the App Group container; in memory while the app's tests run.
    /// The first time, the store is copied there from Application Support. A build that can't use
    /// the App Group keeps it in Application Support.
    static func open() -> Result<Store, Error> {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return open(in: nil) }
        let earlier = URL.applicationSupportDirectory.appending(path: StoreFolder.name, directoryHint: .isDirectory)
        guard let folder = StoreFolder.shared else { return open(in: earlier) }
        return Result { try StoreFolder.fill(folder, from: earlier) }.flatMap { open(in: folder) }
    }

    /// The store in `base`, or in memory when it's nil. A store that `canSync` is false for never
    /// syncs.
    static func open(in base: URL?, canSync: Bool = true) -> Result<Store, Error> {
        Result {
            Store(container: try TasksSchema.open(in: base), folder: base ?? FileManager.default.temporaryDirectory, canSync: canSync)
        }
    }

    init(container: ModelContainer, folder: URL, canSync: Bool = true) {
        let cloudSync = CloudSync(container: container, folder: folder, canSync: canSync)
        model = AppModel(container: container, cloudSync: cloudSync)
        self.folder = folder
        history = HistoryRecording(container: container)
        let inMemory = container.configurations.allSatisfy(\.isStoredInMemoryOnly)
        let index = try? SearchIndex(at: inMemory ? nil : folder.appending(path: Self.searchIndexName))
        let model = model
        searchIndexing = index.map { SearchIndexing(index: $0, container: container) { model.searchRevision += 1 } }
        model.searchIndex = index
    }

    /// The search index's file, beside the store.
    static let searchIndexName = "Search.sqlite"
}

/// The store the app has open.
@MainActor
final class Stores {
    let current: Result<Store, Error>

    /// Opens the store, and gives the app's delegate, and what it works with, its model as soon as
    /// it opens, whether or not a window shows it.
    init() {
        current = Store.open()
        if case .success(let store) = current { AppDelegate.model = store.model }
        AppDelegate.store = current.map(\.model)
    }
}

/// Registers for the pushes that tell sync another device changed something, and the
/// quick-capture shortcut; it also turns off window tabs, opens the main window whenever AppKit
/// asks for a new window, and saves what's being typed when the app quits.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The store's model, or why it couldn't be opened, for the main window.
    @MainActor static var store: Result<AppModel, Error>?
    private var iconBadge: IconBadge?

    @MainActor static weak var model: AppModel? {
        didSet {
            if let model {
                QuickEntryPanel.shared.model = model
            }
            Notifier.shared.model = model
        }
    }

    private let stores: Stores
    private let menuCommands = MenuCommands()

    /// Opens the store, and in Debug builds writes CloudKit's schema when asked.
    override init() {
        stores = Stores()
        super.init()
        #if DEBUG
            if DebugCloudKitSchema.requested {
                Task { @MainActor in
                    await DebugCloudKitSchema.run()
                    exit(0)
                }
            }
        #endif
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        MainMenu.install(model: Self.model, commands: menuCommands)
    }

    /// Item windows keep what they show, to come back with, in secure coding.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// The main window is the app's untitled document: AppKit asks for one as the app starts,
    /// unless it brings back windows of its own, and when the Dock icon is clicked with no window
    /// open. A minimised window it brings out of the Dock itself.
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        MainWindow.open()
        return true
    }

    /// Opens the main window when AppKit hasn't, as when it brought back item windows.
    func applicationDidFinishLaunching(_ notification: Notification) {
        if MainWindow.window == nil { MainWindow.open() }
        UNUserNotificationCenter.current().delegate = Notifier.shared
        NSApp.registerForRemoteNotifications()
        EditorPool.prepare(after: .seconds(2))
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            QuickEntryPanel.shared.update()
            if let model = Self.model {
                let badge = IconBadge(container: model.container, day: model.day)
                badge.start()
                iconBadge = badge
            }
        }
    }

    /// Brings the badge up to date, and records what the Share Sheet saved meanwhile.
    func applicationDidBecomeActive(_ notification: Notification) {
        iconBadge?.update()
        history?.recordNow()
    }

    /// Saves every title and note being typed, as before a sync, and records them.
    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.post(name: .willSync, object: nil)
        history?.recordNow()
    }

    private var history: HistoryRecording? { try? stores.current.get().history }
}
