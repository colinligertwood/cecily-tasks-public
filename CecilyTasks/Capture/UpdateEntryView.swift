import CecilyKit
import SwiftUI
import TasksCore

/// An update quick entry is writing for a journal: the update, kept as its draft until it's
/// added, and what it's about, as its foot names it.
struct UpdateTarget {
    let update: JournalUpdate
    let about: String
}

/// Quick entry writing a journal entry: the Markdown editor, roomy and laid out as quick entry's
/// is, over a large symbol of the Journal, with "What's new?" under it, as faint, until
/// something's typed. Return starts a new line, or the next item of a list, and Tab indents, as in
/// an item's notes. Its foot says what the entry is about; Add Entry, a glass button there, or
/// ⌘Return adds it and closes the panel. Escape, or clicking outside it, closes it and keeps the
/// draft, there again the next time an entry is written about the same item or day.
struct UpdateEntryView: View {
    let target: UpdateTarget
    @Environment(AppModel.self) private var model
    @AppStorage(KeyHints.key) private var showsKeyHints = true

    var body: some View {
        let update = target.update
        VStack(spacing: 0) {
            MarkdownWebEditor(
                text: Binding(get: { update.current }, set: { update.typed($0) }), focusesOnOpen: true, links: model, noteID: update.itemID,
                textScale: 1.1
            )
            .id("\(update.itemID?.uuidString ?? "day")-\(update.generation)")
            .background {
                VStack(spacing: Spacing.medium) {
                    Image(systemName: Page.journal.symbol)
                        .font(.system(size: 96, weight: .light))
                        .opacity(0.7)
                        .accessibilityHidden(true)
                    Text("What's new?")
                        .font(.text(.title))
                        .opacity(update.hasText ? 0 : 1)
                        .accessibilityHidden(update.hasText)
                }
                .foregroundStyle(.quaternary)
            }
            .frame(height: 300)
            .padding(Spacing.large)
            Divider()
            HStack(spacing: Spacing.medium) {
                Label(target.about, systemImage: Page.journal.symbol)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let problem = update.problem {
                    ProblemNote(problem).lineLimit(1)
                }
                Spacer()
                if showsKeyHints {
                    HStack(spacing: Spacing.tight) {
                        KeyCaps(caps: ["esc"], isSmall: true, isDimmed: true)
                        Text("Close")
                    }
                    .foregroundStyle(.secondary)
                }
                Button {
                    QuickEntryPanel.shared.addUpdate()
                } label: {
                    HStack(spacing: Spacing.tight) {
                        Text("Add Entry")
                        if showsKeyHints { KeyCaps(caps: ["⌘", "↩"], isSmall: true, isDimmed: true) }
                    }
                }
                .buttonStyle(.glass)
                .disabled(!update.hasText)
            }
            .font(.text(.detail))
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
        }
        .frame(width: QuickEntryView.width)
        .glassEffect(.regular, in: .rect(cornerRadius: QuickEntryView.cornerRadius))
    }
}
