import CecilyKit
import SwiftUI

/// First run's welcome: the brand's header and what the app is for.
struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss

    #if DEBUG
        /// `-ShowWelcome` shows it at launch, whether or not it's been seen.
        static var isForced: Bool { ProcessInfo.processInfo.arguments.contains("-ShowWelcome") }
    #else
        static let isForced = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            BrandHeader(.tasks)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Welcome to Cecily Tasks")
                .padding(.bottom, Spacing.small)
            Text("Everything you need to do, in one place, so you can choose what to do next.")
                .fixedSize(horizontal: false, vertical: true)
            SheetButtons(title: "Continue", confirm: { dismiss() })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.wide)
        .frame(width: 480)
    }
}
