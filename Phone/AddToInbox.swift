import AppIntents
import TasksCore

/// Adds what's said or typed to the Inbox, a line an item, for Siri, Shortcuts and the Action
/// button.
struct AddToInboxIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Inbox"
    static let description = IntentDescription("Adds an item to the Inbox in Cecily Tasks.")

    @Parameter(title: "Item", requestValueDialog: "What would you like to add?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to the Inbox")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let count = try await PhoneStore.shared.capture(text, source: .siri)
        let dialog: IntentDialog =
            count == 0 ? "There was nothing to add." : count == 1 ? "Added to your Inbox." : "Added \(count) items to your Inbox."
        return .result(dialog: dialog)
    }
}

/// The app's shortcut: Add to Inbox, which Siri offers by name.
struct PhoneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToInboxIntent(),
            phrases: ["Add to \(.applicationName)", "Add to the Inbox in \(.applicationName)"],
            shortTitle: "Add to Inbox",
            systemImageName: "tray.and.arrow.down")
    }
}
