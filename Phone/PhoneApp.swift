import CecilyKit
import SwiftData
import SwiftUI
import TasksCore
import UIKit

/// The iPhone app: every list, each with quick capture, over the person's own store.
@main
struct PhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            switch PhoneStore.shared.opened {
            case .success(let store):
                PhoneRoot(store: store)
                    .environment(store.cloudSync)
                    .environment(store.day)
                    .modelContainer(store.container)
                    .task {
                        store.cloudSync.start()
                        store.badge.start()
                        Self.deleteOldTrash(in: store.container.mainContext)
                    }
            case .failure(let error):
                ContentUnavailableView(
                    "Your tasks won't open", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            }
        }
    }

    /// Deletes what was trashed more than 30 days ago.
    static func deleteOldTrash(in context: ModelContext) {
        context.asUpkeep {
            if TrashList.deleteOld(in: context) > 0 { try? context.save() }
        }
    }
}

/// Registers for the pushes that tell sync another device changed something.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }
}

/// The tabs, with what they share, the lists to move an item to when a row's Move To… is
/// chosen, and what else a row's menu shows. Coming to the front, it brings the day and the badge up to
/// date, shows and records what the Share Sheet added, syncs, reads the calendars again and
/// deletes what was trashed more than 30 days ago; going to the background, it saves and records
/// what's being typed.
private struct PhoneRoot: View {
    let store: PhoneStore.Opened
    @Environment(\.scenePhase) private var phase
    @Environment(\.undoManager) private var undoManager
    @State private var choices = PhoneViewChoices()
    @State private var undo = PhoneUndo()
    @State private var moving = PhoneMoving()
    @State private var rowSheets = PhoneRowSheets()
    @State private var outsideSaves: OutsideSaves
    @State private var outsideRevision = 0

    init(store: PhoneStore.Opened) {
        self.store = store
        _outsideSaves = State(initialValue: OutsideSaves(store.container))
    }

    var body: some View {
        PhoneScreens(outsideRevision: outsideRevision)
            .sheet(item: $moving.item) { PhoneMoveToSheet(item: $0) }
            .rowSheets(rowSheets)
            .environment(choices)
            .environment(undo)
            .environment(moving)
            .environment(rowSheets)
            .onAppear { undo.undoManager = undoManager }
            .onChange(of: undoManager) { _, manager in undo.undoManager = manager }
            .onChange(of: phase) { _, phase in
                if phase == .background {
                    NotificationCenter.default.post(name: .willSync, object: nil)
                    store.history.recordNow()
                }
                guard phase == .active else { return }
                store.day.refresh()
                if outsideSaves.check(store.container) { outsideRevision += 1 }
                store.history.recordNow()
                store.cloudSync.syncNow()
                CalendarFeed.shared.refresh()
                PhoneApp.deleteOldTrash(in: store.container.mainContext)
                store.badge.update()
            }
    }
}
