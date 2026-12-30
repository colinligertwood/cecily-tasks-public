import Foundation
import SwiftData
import TasksCore
import UserNotifications

#if os(macOS)
    import AppKit
#endif

/// Keeps how many items are past their due date on the app's icon, in the system's own badge,
/// whichever context changes it, counting once a run of saves has paused. There's no badge while
/// nothing is. The Mac's Dock shows a badge only for an app allowed one: the first time in a run
/// there's a count while it isn't, the app asks for one, with notifications.
@MainActor
final class IconBadge {
    private let container: ModelContainer
    private let day: TasksDay
    private var observer: (any NSObjectProtocol)?
    private var pending: Task<Void, Never>?
    #if os(macOS)
        private var hasAskedForBadge = false
    #endif

    init(container: ModelContainer, day: TasksDay) {
        self.container = container
        self.day = day
    }

    /// Shows the count, asking first where the system needs it, and follows every save from then on.
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateSoon() }
        }
        #if os(macOS)
            update()
        #else
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.badge])
                update()
            }
        #endif
    }

    private func updateSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }

    func update() {
        let counted = FetchDescriptor<Item>(predicate: #Predicate { $0.statusRaw == "open" && $0.trashedAt == nil })
        guard let items = try? container.mainContext.fetch(counted) else { return }
        let overdue = ListCounts(items, today: day.today).overdue
        #if os(macOS)
            NSApp.dockTile.badgeLabel = overdue > 0 ? overdue.formatted() : nil
            if overdue > 0 { askForBadge() }
        #else
            UNUserNotificationCenter.current().setBadgeCount(overdue, withCompletionHandler: nil)
        #endif
    }

    #if os(macOS)
        private func askForBadge() {
            guard !hasAskedForBadge else { return }
            hasAskedForBadge = true
            Task {
                let center = UNUserNotificationCenter.current()
                guard await center.notificationSettings().badgeSetting != .enabled else { return }
                _ = try? await center.requestAuthorization(options: Notifier.permissions)
            }
        }
    #endif
}
