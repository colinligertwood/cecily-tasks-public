import CecilyKit
import SwiftUI
import TasksCore

/// Settings: iCloud sync, what it's doing, and whether Agenda shows the calendars' events.
struct PhoneSettingsView: View {
    @Environment(CloudSync.self) private var cloudSync

    var body: some View {
        Form {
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
                        Text(result).foregroundStyle(.secondary)
                    }
                    Button(cloudSync.isSyncing ? "Syncing…" : "Sync Now") { cloudSync.syncNow() }
                        .disabled(cloudSync.isSyncing)
                }
                if let problem = cloudSync.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.problem)
                }
                if let message = cloudSync.message {
                    Text(message).foregroundStyle(.secondary)
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Text(
                    "Your tasks stay in your own iCloud account. Changes are saved on this iPhone as you make them, and sent within a few seconds."
                )
            }
            CalendarSettings()
        }
        .clearOfBar()
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inlineLarge)
        .task { await cloudSync.checkAccount() }
    }

    private static func time(_ date: Date?) -> String {
        date.map { $0.formatted(date: .omitted, time: .standard) } ?? "Not yet"
    }
}

/// Whether Agenda shows the calendars' events, what to do when it can't see them, and how far
/// ahead each calendar shows.
private struct CalendarSettings: View {
    var body: some View {
        let feed = CalendarFeed.shared
        Section {
            Toggle("Show Calendar Events", isOn: Binding(get: { feed.isOn }, set: { feed.setOn($0) }))
            if feed.isOn, feed.access == .refused {
                Text("Cecily Tasks can't see your calendars. Allow it in Settings ▸ Privacy & Security ▸ Calendars.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Calendars")
        } footer: {
            Text("Always shows a calendar's events on every stop. Next Week shows them only through next week.")
        }
        ForEach(accounts, id: \.self) { account in
            Section(account.isEmpty ? "Other" : account) {
                ForEach(feed.calendars.filter { $0.account == account }) { calendar in
                    Picker(selection: Binding(get: { calendar.reach }, set: { feed.setReach($0, of: calendar.id) })) {
                        Text("Always").tag(CalendarReach.always)
                        Text("Next Week").tag(CalendarReach.thisWeek)
                        Text("Off").tag(CalendarReach.off)
                    } label: {
                        Label {
                            Text(calendar.title)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .font(.caption2)
                                .foregroundStyle(calendar.color)
                        }
                    }
                }
            }
        }
    }

    private var accounts: [String] {
        CalendarFeed.shared.calendars.map(\.account).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
