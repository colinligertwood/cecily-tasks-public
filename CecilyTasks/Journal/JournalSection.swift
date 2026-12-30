import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// An item's journal, in its window in place of its notes: each day it was written about or
/// changed, in time order, in a table of rows (`JournalTable`) that opens at its end, then under
/// it, apart from its scrolling, a pen button, which writes an update in quick entry.
struct JournalSection: View {
    let item: Item
    @Environment(AppModel.self) private var model

    var body: some View {
        JournalContent(itemID: item.id, update: model.journalUpdate(for: item.id), about: item.displayTitle)
            .id(item.id)
    }
}

/// An event's journal: the journal of the note linked to its series, as the note's own window
/// shows it. With none linked, it's empty, and the first update added makes the note, as the
/// event's notes do.
struct EventJournal: View {
    let event: CalendarEvent
    @Environment(AppModel.self) private var model
    @Query(filter: ReferenceList.openNotes) private var notes: [Item]

    var body: some View {
        let note = AgendaEvents.linkedNote(for: event, in: notes)
        let id = note?.id ?? AgendaEvents.noteID(for: event.seriesID)
        let making: JournalUpdate.Making = { [event] context in
            let found = AgendaEvents.note(for: event, in: context)
            return (found.note, found.undo)
        }
        JournalContent(itemID: id, update: model.journalUpdate(for: id, making: note != nil ? nil : making), about: event.displayTitle)
            .id(id)
    }
}

private struct JournalContent: View {
    let itemID: UUID
    let update: JournalUpdate
    let about: String
    @Environment(AppModel.self) private var model
    @State private var feed = JournalFeed()

    var body: some View {
        let kind = JournalKind.item(itemID)
        VStack(alignment: .leading, spacing: Spacing.medium) {
            JournalTable(rows: feed.kind == kind ? feed.rows : [], kind: kind, startsAtEnd: true, followsEntries: true)
                .overlay {
                    if feed.kind == kind && feed.isEmpty {
                        EmptyList(
                            "Nothing yet", symbol: Page.journal.symbol,
                            description: "Entries you write here, and the changes you make to this item, are kept by the day."
                        ).notAList()
                    }
                }
            JournalFoot(update: update, about: about)
        }
        .feeding(feed, kind, model: model)
    }
}

/// A journal's foot: a pen button, New Journal Entry, which writes an update about what the journal is for in
/// quick entry (`UpdateEntryView`), and while one's been started and not added, a line saying so.
struct JournalFoot: View {
    let update: JournalUpdate
    let about: String
    @Environment(AppModel.self) private var model
    @AppStorage(KeyHints.key) private var showsKeyHints = true

    var body: some View {
        HStack(spacing: Spacing.small) {
            if update.hasText {
                Text("An entry is started and not yet added.")
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("New Journal Entry", systemImage: "square.and.pencil") { model.write(update, about: about) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(
                    showsKeyHints
                        ? "New Journal Entry (\(KeyCommand.addJournalEntry.chord.map(KeyCommand.label) ?? ""))"
                        : "New Journal Entry")
        }
    }
}

/// One row of a journal (`JournalRow`), in one measure: a day's heading, as Agenda's days are; or after its
/// time, in a hanging margin, a written entry, drawn as Markdown, under its item's title on a
/// day's page; or an item's changes on a day: the lines added to its notes, as Markdown beside a
/// quotation bar, then the
/// changes that matter, said, then its subtasks', and the rest only named, in grey. An item with
/// nothing that matters is one grey line. Lines about another item start with its title, which
/// opens it.
struct JournalRowView: View {
    let row: JournalRow
    let look: JournalLook
    private var words: JournalWords { look.words }
    private var scale: CGFloat { look.scale }
    private var notesShown: Int? { look.notesShown }
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var baseMeasure: CGFloat = 600
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let selected = prominence == .increased ? Color(nsColor: .alternateSelectedControlTextColor) : nil
        content
            .foregroundStyle(selected.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .tint(selected)
            .frame(maxWidth: baseMeasure * scale, alignment: .leading)
            .padding(.top, isDay ? Spacing.medium : row.hasRoomAbove ? Spacing.small : Spacing.tight)
            .padding(.bottom, row.hasRoomBelow ? Spacing.small : Spacing.tight)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isDay: Bool {
        if case .day = row.content { true } else { false }
    }

    @ViewBuilder private var content: some View {
        switch row.content {
        case .day(let day):
            Text(words.said(day))
                .font(.text(.label, scale: scale))
        case .written(_, let at, let text, let heading):
            margin(at) {
                if let heading { titleLine(heading) }
                NotesMarkdown(markdown: text, scale: scale)
            }
        case .changes(let group, let showsTitle):
            margin(group.last, quiet: group.isQuiet) { changes(of: group, showsTitle: showsTitle) }
        case .several(let groups):
            let quiet = groups.allSatisfy(\.isQuiet)
            margin(row.at ?? .now, quiet: quiet) {
                Text(words.several(groups))
                    .font(.text(.row, scale: scale))
                    .foregroundStyle(quiet ? .tertiary : .secondary)
            }
        }
    }

    /// `content` after its time, in the margin.
    private func margin(_ time: Date, quiet: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Text(time, format: .dateTime.hour().minute())
                .font(.text(.detail, scale: scale))
                .monospacedDigit()
                .foregroundStyle(quiet ? .tertiary : .secondary)
                .frame(width: timeWidth * scale, alignment: .trailing)
            VStack(alignment: .leading, spacing: Spacing.tight) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The item's title, which opens it, and where it was, in grey.
    private func titleLine(_ group: JournalGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            title(of: group).font(.text(.row, scale: scale))
                .pointerStyle(group.isGone ? .default : .link)
            if let place = group.place {
                Text(place).font(.text(.detail, scale: scale)).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(group.isGone ? .secondary : .primary)
    }

    @ViewBuilder private func changes(of group: JournalGroup, showsTitle: Bool) -> some View {
        if group.isQuiet {
            if showsTitle {
                title(of: group).font(.text(.row, scale: scale)).foregroundStyle(.tertiary)
                    .pointerStyle(group.isGone ? .default : .link)
            } else {
                Text(words.also(group.mundane, alone: true) ?? "").font(.text(.row, scale: scale)).foregroundStyle(.tertiary)
            }
        } else {
            if showsTitle { titleLine(group) }
            if !group.added.isEmpty || group.removed > 0 { notes(of: group) }
            let told = words.told(group)
            if !told.isEmpty {
                Text(told.joined(separator: " ")).font(.text(.row, scale: scale)).foregroundStyle(.secondary)
            }
            if let also = words.also(group.mundane) {
                Text(also).font(.text(.detail, scale: scale)).foregroundStyle(.tertiary)
            }
        }
    }

    /// The item's title, a link that opens it, unless it's gone.
    private func title(of group: JournalGroup) -> Text {
        Text(JournalWords.title(group))
    }

    /// The lines added to the notes, drawn as Markdown beside a quotation bar, and how many more
    /// were added and taken out.
    @ViewBuilder private func notes(of group: JournalGroup) -> some View {
        let shown = notesShown.map { group.added.count - $0 < 3 ? group.added : Array(group.added.prefix($0)) } ?? group.added
        if !shown.isEmpty {
            NotesMarkdown(markdown: JournalWords.quoted(shown), scale: scale)
                .padding(.leading, Spacing.medium)
                .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: Spacing.hairline) }
                .padding(.vertical, Spacing.hairline)
        }
        if let counts = words.notesCounts(notShown: group.added.count - shown.count, takenOut: group.removed, afterLines: !shown.isEmpty) {
            Text(counts)
                .font(.text(.detail, scale: scale))
                .foregroundStyle(.secondary)
                .padding(.leading, Spacing.medium + Spacing.hairline)
        }
    }
}
