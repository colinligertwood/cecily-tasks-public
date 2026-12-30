import SwiftUI
import TasksCore

/// Calendar events: which calendars are shown, by account, and how often they're checked for changes.
/// With no access to the calendars, a way to allow it.
struct CalendarSettings: View {
    private let feed = CalendarFeed.shared

    var body: some View {
        Form {
            Section {
                Picker("Check for Changes", selection: Binding(get: { feed.checkMinutes }, set: { feed.setCheckMinutes($0) })) {
                    ForEach(CalendarFeed.checkIntervals, id: \.self) { minutes in
                        Text(minutes == 1 ? "Every Minute" : "Every \(minutes) Minutes").tag(minutes)
                    }
                }
            } footer: {
                Text(
                    "Cecily asks your device to check your calendar accounts this often. How quickly changes arrive depends on each account's own setting for refreshing calendars."
                )
            }
            if feed.access == .notAsked {
                Section {
                    Text("Cecily needs access to your calendars to show their events.")
                    Button("Allow Access…") { feed.askIfNeeded() }
                }
            }
            if feed.access == .refused {
                Section {
                    Text("Cecily isn't allowed to see your calendars.")
                    Button("Open System Settings") { Self.openPrivacySettings() }
                }
            }
            ForEach(accounts, id: \.self) { account in
                Section(account.isEmpty ? "Other" : account) {
                    ForEach(feed.calendars.filter { $0.account == account }) { calendar in
                        Toggle(
                            isOn: Binding(get: { calendar.reach != .off }, set: { feed.setReach($0 ? .always : .off, of: calendar.id) })
                        ) {
                            Label {
                                Text(calendar.title)
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(calendar.color)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { feed.refresh() }
    }

    private var accounts: [String] {
        feed.calendars.map(\.account).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Opens the part of System Settings where apps are allowed to see the calendars.
    static func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url)
    }
}
