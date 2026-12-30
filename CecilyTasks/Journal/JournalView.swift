import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The Journal: the days picked in the window's calendar. Its lines are in time order: what was
/// written, about the day and about items, and every change to an item, each after its item's title,
/// which opens it. With several days picked, each with something in it is under its name, and the
/// page starts at the first; today alone opens at its end. While today is one of the days, the pen
/// button that writes an update about it in quick entry is under them, apart from their scrolling.
/// Over the page is a filter bar like every list's (`FilterBar`): while its field has words, it shows
/// every day's lines with them, newest day first; Clear Filter, and picking days, clear it. An item
/// that can't be opened, deleted or in the Trash, shows its journal here instead, with Back (Go ▸
/// Back, ⌘[) to the days.
struct JournalView: View {
    @Environment(AppModel.self) private var model
    @State private var feed = JournalFeed()
    @State private var aligned = AlignedTable()

    var body: some View {
        let days = model.days
        let words = (model.listWords[.journal] ?? "").trimmingCharacters(in: .whitespaces)
        let filtering = !ItemSearch.isEmpty(words)
        Group {
            if let item = model.journalItem {
                JournalItemPage(itemID: item)
                    .id(item)
            } else {
                // One bar over both the days and what the filter finds, so the Filter field keeps
                // the cursor as the page changes under it.
                ZStack {
                    if filtering {
                        JournalWordsPage(words: words, feed: feed, aligned: aligned)
                    } else {
                        JournalDaysPage(days: days, today: model.today, update: model.journalUpdate(for: nil), feed: feed, aligned: aligned)
                            .id(days)
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) { JournalBar(model: model, aligned: aligned) }
                .feeding(feed, filtering ? .words(words) : .days(days), model: model)
            }
        }
        .navigationTitle(model.windowTitle)
        .navigationSubtitle(model.journalItem != nil ? "" : filtering ? "Every day" : days.name(today: model.today))
    }
}

/// The Journal's filter bar, as every list's is (`FilterBar`).
private struct JournalBar: NSViewRepresentable {
    let model: AppModel
    /// The table under the bar, whose rows it lines up with.
    let aligned: AlignedTable

    func makeNSView(context: NSViewRepresentableContext<Self>) -> StripView {
        let bar = FilterBar(model: model, page: .journal)
        bar.rowInsets.rowEdges = { [aligned] in aligned.rowEdges }
        return StripView(content: bar)
    }

    func updateNSView(_ strip: StripView, context: NSViewRepresentableContext<Self>) {
        guard let bar = strip.content as? FilterBar else { return }
        bar.show()
        bar.rowInsets.updateSoon()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView strip: StripView, context: NSViewRepresentableContext<Self>) -> CGSize? {
        CGSize(width: proposal.width ?? strip.fittingSize.width, height: strip.fittingSize.height)
    }
}

/// Every day's lines with `words`, newest day first, each under its day's name, from the
/// Journal's feed; when there are none, a line saying so.
private struct JournalWordsPage: View {
    let words: String
    let feed: JournalFeed
    let aligned: AlignedTable

    var body: some View {
        let kind = JournalKind.words(words)
        JournalTable(rows: feed.kind == kind ? feed.rows : [], kind: kind, fillsPage: true, aligned: aligned)
            .overlay {
                if feed.kind == kind && feed.isEmpty {
                    EmptyList(
                        "Nothing with those words", symbol: Page.journal.symbol,
                        description: "No entry or change on any day has every word typed, in what was written or in its item's title."
                    ).notAList()
                }
            }
    }
}

/// The journal of an item that can't be opened, deleted or in the Trash: a bar with Back and its
/// title, saying where it is, then its days, in time order.
private struct JournalItemPage: View {
    let itemID: UUID
    @Environment(AppModel.self) private var model
    @State private var feed = JournalFeed()

    var body: some View {
        let kind = JournalKind.item(itemID)
        JournalTable(rows: feed.kind == kind ? feed.rows : [], kind: kind, fillsPage: true)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: Spacing.small) {
                    Button("Back", systemImage: "chevron.left") { model.journalItem = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Back to the days picked")
                    Text(feed.title.isEmpty ? "Untitled" : feed.title)
                        .font(.text(.heading))
                        .padding(.leading, Spacing.tight)
                    Text(feed.hasItem ? "In the Trash" : "Deleted")
                        .font(.text(.detail))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, Spacing.wide)
                .padding(.vertical, Spacing.small)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) { Divider() }
            }
            .feeding(feed, kind, model: model)
    }
}

/// The days picked, from the Journal's feed.
private struct JournalDaysPage: View {
    let days: DayRun
    let today: LocalDate
    let update: JournalUpdate
    let feed: JournalFeed
    let aligned: AlignedTable
    @Environment(AppModel.self) private var model

    var body: some View {
        let kind = JournalKind.days(days)
        let hasToday = days.contains(today)
        VStack(alignment: .leading, spacing: Spacing.medium) {
            JournalTable(
                rows: feed.kind == kind ? feed.rows : [], kind: kind, fillsPage: true, startsAtEnd: days == DayRun(today),
                followsEntries: hasToday, aligned: aligned)
            if hasToday {
                JournalFoot(update: update, about: model.dayUpdateName)
                    .padding(.horizontal, Spacing.wide)
                    .padding(.bottom, Spacing.medium)
            }
        }
        .overlay {
            if feed.kind == kind && feed.isEmpty {
                let words = days.emptyJournal(today: today)
                EmptyList(words.title, symbol: Page.journal.symbol, description: words.line).notAList()
            }
        }
    }
}
