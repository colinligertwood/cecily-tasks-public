import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A pane of Settings, as tall as what it shows up to 640 points, scrolling beyond, with the
/// model, sync and store it works with: General (iCloud sync, quick
/// entry, the Overview, windows and links), Notifications, Calendars, Areas or Contexts.
struct SettingsPaneView: View {
    let pane: SettingsPane
    let model: AppModel

    var body: some View {
        StoreContent(model: model, rebuildsForOutsideSaves: false) { content }
            .frame(width: 480)
            .frame(maxHeight: 640)
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: GeneralSettings()
        case .notifications: NotificationSettingsView()
        case .calendars: CalendarSettings()
        case .areas: AreasSettings()
        case .contexts: ContextsSettings()
        }
    }
}

/// The settings that aren't areas, contexts, notifications or calendars.
private struct GeneralSettings: View {
    var body: some View {
        Form {
            SyncSettings()
            QuickEntrySettings()
            OverviewSettings()
            WindowSettings()
            RequiredDetailsSettings()
            LinkSettings()
        }
        .formStyle(.grouped)
    }
}

/// Whether sync is on and what it's doing, in plain words.
private struct SyncSettings: View {
    @Environment(CloudSync.self) private var cloudSync

    var body: some View {
        Section {
            LabeledContent("iCloud Account", value: cloudSync.account ?? "Checking…")
            Toggle(
                "Sync with iCloud",
                isOn: Binding(
                    get: { cloudSync.isOn },
                    set: { on in
                        if on { Task { await cloudSync.turnOn() } } else { cloudSync.turnOff() }
                    })
            )
            .disabled(cloudSync.isWorking)
            if cloudSync.isOn {
                LabeledContent("Waiting to Send", value: "\(cloudSync.pendingCount)")
                LabeledContent("Last Sent", value: Self.time(cloudSync.lastSent))
                LabeledContent("Last Checked for Changes", value: Self.time(cloudSync.lastFetched))
                if let result = cloudSync.lastResult {
                    Text(result).font(.text(.detail)).foregroundStyle(.secondary)
                }
                Button(cloudSync.isSyncing ? "Syncing…" : "Sync Now") { cloudSync.syncNow() }
                    .disabled(cloudSync.isSyncing)
            }
            if let problem = cloudSync.problem {
                Label {
                    Text(problem)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.problem)
                }
            }
            if let message = cloudSync.message {
                Text(message).font(.text(.detail)).foregroundStyle(.secondary)
            }
            ForEach(cloudSync.lostEdits, id: \.self) { lost in
                Text("\(lost) was deleted on another device before your change reached iCloud.")
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
            }
            ConflictedCopies()
        } header: {
            Text("iCloud Sync")
        } footer: {
            Text("Your tasks stay in your own iCloud account. Changes are saved on this device as you make them, and sent within a few seconds.")
        }
        .task { await cloudSync.checkAccount() }
    }

    private static func time(_ date: Date?) -> String {
        date.map { $0.formatted(date: .omitted, time: .standard) } ?? "Not yet"
    }
}

/// Notes changed on two devices at once: the versions that didn't win, kept for 30 days.
private struct ConflictedCopies: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \ConflictedCopy.createdAt, order: .reverse) private var copies: [ConflictedCopy]

    var body: some View {
        if !copies.isEmpty {
            DisclosureGroup("Conflicted Copies (\(copies.count))") {
                ForEach(copies) { copy in
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(copy.text).lineLimit(4)
                        Text(copy.createdAt, format: .dateTime.day().month().hour().minute()).font(.text(.detail)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contextMenu {
                        Button("Delete", role: .destructive) {
                            model.context.delete(copy)
                            model.save()
                        }
                    }
                }
                Text("The version that reached iCloud last was kept; these are the others.").font(.text(.detail)).foregroundStyle(.secondary)
            }
        }
    }
}

/// Quick entry's shortcut and the journal entry's, under their heading, each with None to turn it
/// off. While macOS has the same keys switched on for one of its own shortcuts, a line under it
/// says so, with a way to the system's keyboard settings, checked as it opens, as the shortcut
/// changes and each time the app comes forward; ⌘J for the journal entry says it takes ⌘J from
/// other apps.
private struct QuickEntrySettings: View {
    @AppStorage(QuickEntryPanel.shortcutKey) private var shortcut = QuickEntryPanel.Shortcut.controlOptionSpace
    @AppStorage(QuickEntryPanel.journalShortcutKey) private var journalShortcut = QuickEntryPanel.Shortcut.controlOptionJ
    @Environment(\.openURL) private var openURL
    @State private var isTakenByMacOS = false
    @State private var isJournalTakenByMacOS = false

    var body: some View {
        Section {
            Picker("Shortcut", selection: $shortcut) {
                ForEach(QuickEntryPanel.Shortcut.quickEntry) { option in
                    Text(option.label).tag(option)
                }
            }
            .onChange(of: shortcut) {
                QuickEntryPanel.shared.update()
                checkMacOS()
            }
            if isTakenByMacOS {
                takenByMacOS(shortcut, opening: "quick entry")
            }
            Picker("Journal Entry", selection: $journalShortcut) {
                ForEach(QuickEntryPanel.Shortcut.journalEntry) { option in
                    Text(option.label).tag(option)
                }
            }
            .onChange(of: journalShortcut) {
                QuickEntryPanel.shared.update()
                checkMacOS()
            }
            if isJournalTakenByMacOS {
                takenByMacOS(journalShortcut, opening: "a journal entry")
            }
            if journalShortcut == .commandJ {
                Label {
                    Text("Other apps don't get ⌘J while Cecily Tasks is open.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.caution)
                }
            }
        } header: {
            Text("Quick Entry")
        } footer: {
            Text(
                "A small window to add to your Inbox from any app, opened with its shortcut, or to write in your journal about the day with Journal Entry's. Choose None to turn one off."
            )
        }
        .task { checkMacOS() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            checkMacOS()
        }
    }

    private func checkMacOS() {
        isTakenByMacOS = shortcut.isTakenByMacOS
        isJournalTakenByMacOS = journalShortcut.isTakenByMacOS
    }

    /// Says macOS uses `chosen` for a shortcut of its own, with a way to its keyboard settings.
    @ViewBuilder private func takenByMacOS(_ chosen: QuickEntryPanel.Shortcut, opening what: String) -> some View {
        Label {
            Text(
                "macOS uses \(chosen.label) for a shortcut of its own, so \(what) may not open with it, or may close as soon as it does. Choose another, or turn macOS's off in System Settings ▸ Keyboard ▸ Keyboard Shortcuts."
            )
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.caution)
        }
        Button("Open System Settings") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { openURL(url) }
        }
    }
}

/// How many items the board's Today holds before its count says it's over.
private struct OverviewSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Limit Today", selection: $model.todayLimit) {
                ForEach([0] + AppModel.todayLimits, id: \.self) { Text(ListChoices.todayLimitName($0)).tag($0) }
            }
        } header: {
            Text("Agenda's Board")
        } footer: {
            Text(
                "Agenda's Board shows the day's work in columns: the Inbox, Tasks, Today, Waiting, and what's done today. Today's count says when it holds more than its limit."
            )
        }
    }
}

private struct WindowSettings: View {
    @AppStorage(ItemTabs.key) private var opensInTabs = true

    var body: some View {
        Section {
            Toggle("Open Items in Tabs", isOn: $opensInTabs)
        } header: {
            Text("Windows")
        } footer: {
            Text("Items and events you open share one window, as tabs, apart from the main window. Off, each opens in a window of its own.")
        }
    }
}

/// The apps that open web and email links.
private struct LinkSettings: View {
    var body: some View {
        Section {
            ForEach(LinkApps.Kind.allCases) { LinkAppPicker(kind: $0) }
        } header: {
            Text("Links")
        } footer: {
            Text(
                "Web and email links in notes, in an event's calendar notes, and an event's link open in these apps. Join opens a meeting in its own app."
            )
        }
    }
}

/// The app that opens a kind of link: the Mac's default, or one of the apps that can open it.
private struct LinkAppPicker: View {
    let kind: LinkApps.Kind
    @AppStorage private var bundleID: String
    @State private var apps: [LinkApps.LinkApp] = []
    @State private var systemDefault: LinkApps.LinkApp?

    init(kind: LinkApps.Kind) {
        self.kind = kind
        _bundleID = AppStorage(wrappedValue: "", kind.key)
    }

    var body: some View {
        Picker(kind.label, selection: selection) {
            Text(systemDefault.map { "Default (\($0.name))" } ?? "Default").tag("")
            Divider()
            ForEach(apps) { app in
                Label {
                    Text(app.name)
                } icon: {
                    Image(nsImage: app.icon)
                }
                .tag(app.bundleID)
            }
        }
        .task {
            apps = LinkApps.apps(for: kind)
            systemDefault = LinkApps.systemDefault(for: kind)
        }
    }

    /// The chosen app, or the default when it isn't one of the apps offered.
    private var selection: Binding<String> {
        Binding(
            get: { apps.contains { $0.bundleID == bundleID } ? bundleID : "" },
            set: { bundleID = $0 })
    }
}
