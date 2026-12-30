import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// What's been typed into quick entry and the details chosen for it, kept while the panel
/// is closed until it's added or cancelled, and the details it has for those not chosen: the
/// list's it was opened for. While `update` is set, quick entry writes that update for a journal
/// instead (`UpdateEntryView`).
@MainActor
@Observable
final class QuickEntryDraft {
    var text = ""
    var details = CaptureDetails()
    var defaults = CaptureDetails()
    /// The list it was opened from, if it was opened from one.
    var openedFrom: Page?
    /// Whether it's added done, as from the Overview's Done Today.
    var addsDone = false
    /// The journal update being written, in place of an item.
    var update: UpdateTarget?

    func clear() {
        text = ""
        details = CaptureDetails()
    }

    /// Adds the item and clears it for the next, keeping the defaults, when its first line has
    /// a title.
    func add(to model: AppModel) {
        guard model.add(entry: text, details: details, defaults: defaults, done: addsDone) else { return }
        clear()
    }
}

/// Quick entry on the Mac: the Markdown editor, over a large symbol of the list the item goes
/// in, with "What's on your mind?" under it, as faint, until something's typed; its first line
/// the item's title and the lines after it its notes, and below it the
/// details it can be given, in the inspector's groups, with the list first and who it's
/// waiting for while that's Waiting. A detail chosen here, as a value or as None, wins over the
/// one the first line's tokens name, which each column shows as they're typed, and that wins
/// over the draft's defaults, the list's it was opened for; the area is the lists' until
/// another's chosen. Each detail's editor opens with the key that opens it in the inspector.
/// Add, a glass button at its foot, or ⌘Return, adds it and clears it for the next; Add is greyed
/// out until the first line has a title. Escape clears it and closes.
struct QuickEntryView: View {
    let draft: QuickEntryDraft
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @Query(sort: \Area.sortOrder) private var areas: [Area]
    @Query(sort: \Context.sortOrder) private var contexts: [Context]
    @Query(filter: InboxList.open) private var inbox: [Item]
    @Query(filter: #Predicate<Item> { $0.statusRaw == "open" }) private var openItems: [Item]
    @State private var editing: ItemField?
    @State private var isChoosingList = false
    /// The detail whose editor is naming someone new, Waiting For or For, in place of choosing
    /// among the people.
    @State private var namingPerson: ItemField?
    @AppStorage(KeyHints.key) private var showsKeyHints = true

    static let width: CGFloat = 680
    /// The radius of its corners, and its window's.
    static let cornerRadius: CGFloat = 24
    private static let repeats = ["every day", "every weekday", "every week", "every 2 weeks", "every month", "every year"]

    var body: some View {
        if let update = draft.update {
            UpdateEntryView(target: update)
        } else {
            itemEntry
        }
    }

    private var itemEntry: some View {
        @Bindable var draft = draft
        let projects = projects
        let vocabulary = CaptureVocabulary(
            projects: projects.map(\.title), contexts: contexts.filter { !$0.isHidden }.map(\.name), meetings: meetings.map(\.title))
        let known = Known(parsed: Capture.entry(draft.text, today: model.today, vocabulary: vocabulary).draft, projects: projects)
        return VStack(spacing: 0) {
            MarkdownWebEditor(
                text: $draft.text, focusesOnOpen: true, textScale: 1.3, firstLineIsTitle: true
            )
            .background {
                let isEmpty = draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                VStack(spacing: Spacing.medium) {
                    Image(systemName: draft.addsDone ? BoardColumnPlace.items(.doneToday).symbol : landing(known).symbol)
                        .font(.system(size: 96, weight: .light))
                        .opacity(0.7)
                        .accessibilityHidden(true)
                    Text("What's on your mind?")
                        .font(.text(.title))
                        .opacity(isEmpty ? 1 : 0)
                        .accessibilityHidden(!isEmpty)
                }
                .foregroundStyle(.quaternary)
            }
            .frame(height: 170)
            .padding(Spacing.large)
            Divider()
            HStack(alignment: .top, spacing: Spacing.wide) {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    column(.when, [.due, .scheduled, .repeats], known: known)
                    column(.who, [.waitingFor, .promisedTo], known: known)
                }
                column(.doing, [.contexts, .timeEstimate, .energy], known: known)
                column(.belongs, [.area, .project, .fromMeeting, .raiseAt], known: known)
            }
            .padding(Spacing.large)
            Divider()
            HStack {
                Text(inbox.count == 1 ? "1 item in the Inbox" : "\(inbox.count) items in the Inbox")
                    .foregroundStyle(.secondary)
                Spacer()
                if showsKeyHints {
                    keyLegend
                }
                Button {
                    draft.add(to: model)
                } label: {
                    HStack(spacing: Spacing.tight) {
                        Text(draft.addsDone ? "Add as Done" : "Add to \(Self.page(of: list).rawValue)")
                        if showsKeyHints { KeyCaps(caps: ["⌘", "↩"], isSmall: true, isDimmed: true) }
                    }
                }
                .buttonStyle(.glass)
                .disabled(known.parsed.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .font(.text(.detail))
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
        }
        .frame(width: Self.width)
        .glassEffect(.regular, in: .rect(cornerRadius: Self.cornerRadius))
    }

    /// The panel's own keys: ⌘O opens the app's window and Escape discards what's typed, closing
    /// the panel. Add shows its own.
    private var keyLegend: some View {
        HStack(spacing: Spacing.medium) {
            legendItem(["⌘", "O"], "Open Cecily Tasks")
            legendItem(["esc"], SheetWords.discard)
        }
        .foregroundStyle(.secondary)
    }

    private func legendItem(_ caps: [String], _ name: String) -> some View {
        HStack(spacing: Spacing.tight) {
            KeyCaps(caps: caps, isSmall: true, isDimmed: true)
            Text(name)
        }
    }

    /// What the first line's tokens name, and the tasks a new item can go under.
    private struct Known {
        let parsed: CaptureDraft
        let projects: [Item]
    }

    private func column(_ group: ItemField.Group, _ fields: [ItemField], known: Known) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(group.name)
                .font(.text(.section))
            if group == .belongs {
                detailRow("List", symbol: "tray.2", chord: KeyCommand.list.chord) {
                    valueButton(Self.page(of: list).rawValue, chord: KeyCommand.list.chord) { isChoosingList = true }
                        .choiceMenu(isPresented: $isChoosingList) {
                            Choices(
                                (isUnderNote ? [.reference] : Self.lists).map { bucket in
                                    Choices.Choice(Self.page(of: bucket).rawValue, isOn: list == bucket) {
                                        draft.details.bucket = .chosen(bucket)
                                    }
                                })
                        }
                }
            }
            ForEach(fields, id: \.self) { field in
                let chord = KeyCommand.opening(.field(field))?.chord
                detailRow(field.placeholder, symbol: field.symbol, chord: chord) {
                    valueButton(value(field, known: known), chord: chord) { editing = field }
                        .popover(isPresented: isEditing(field, inPopover: true)) { editor(field, known: known) }
                        .choiceMenu(isPresented: isEditing(field, inPopover: false)) { choices(field, known: known) }
                }
                .disabled((field == .waitingFor && list != .waiting) || (list == .reference && !ItemField.ofNotes.contains(field)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A detail's name and symbol, with its key, and `button`, showing its value, at its end.
    private func detailRow(_ name: String, symbol: String, chord: KeyboardShortcut?, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: Spacing.small) {
            Label {
                HStack(spacing: Spacing.small) {
                    Text(name)
                    if showsKeyHints, let chord {
                        Text(KeyCommand.label(chord))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            } icon: {
                Image(systemName: symbol)
            }
            .labelStyle(DetailLabelStyle())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer(minLength: Spacing.tight)
            button()
        }
    }

    /// A detail's value as a button that opens its editor, with the detail's key: "None" when it
    /// has none.
    private func valueButton(_ value: String?, chord: KeyboardShortcut?, edit: @escaping () -> Void) -> some View {
        Button(action: edit) {
            Text(value ?? "None")
        }
        .keyboardShortcut(chord)
        .buttonStyle(.bordered)
        .lineLimit(1)
    }

    /// The lists an item can be added to.
    private static let lists = Bucket.choosable

    /// The list the item goes in: Notes under a note, or else the one chosen, or else the
    /// defaults', or the Inbox.
    private var list: Bucket {
        isUnderNote ? .reference : draft.details.bucket.or(nil, else: draft.defaults.bucket) ?? .inbox
    }

    /// Whether the task chosen to go under, or the defaults', is a note, which
    /// takes only notes.
    private var isUnderNote: Bool {
        guard let id = draft.details.project.over(draft.defaults.project).or(nil) else { return false }
        return openItems.first { $0.id == id }?.bucket == .reference
    }

    /// The list the item will be seen in once it's added: Waiting for Waiting; for Tasks,
    /// Agenda when it was opened from Agenda and has a day there, or else Tasks; otherwise
    /// the list chosen.
    private func landing(_ known: Known) -> Page {
        guard list == .action else { return Self.page(of: list) }
        let parsed = known.parsed
        let scheduled = draft.details.scheduled.or(parsed.scheduledDate, else: draft.defaults.scheduled)
        let due = draft.details.due.or(parsed.dueDate, else: draft.defaults.due)
        return draft.openedFrom == .agenda && (scheduled != nil || due != nil) ? .agenda : .actions
    }

    static func page(of bucket: Bucket) -> Page {
        Page.allCases.first { $0.rawValue == bucket.listName } ?? .inbox
    }

    /// Whether `field` is being edited, in a popover (a day, or naming someone new) or else in a
    /// menu of choices.
    private func isEditing(_ field: ItemField, inPopover: Bool) -> Binding<Bool> {
        Binding(
            get: { editing == field && ([.scheduled, .due].contains(field) || namingPerson == field) == inPopover },
            set: { if !$0 { editing = nil } })
    }

    /// What the detail is: the one chosen, or else what the first line's tokens name, or the
    /// lists' area.
    private func value(_ field: ItemField, known: Known) -> String? {
        let details = draft.details
        let defaults = draft.defaults
        let parsed = known.parsed
        switch field {
        case .waitingFor:
            return waitingFor.isEmpty ? nil : waitingFor
        case .promisedTo:
            return promisedTo.isEmpty ? nil : promisedTo.joined(separator: ", ")
        case .area:
            return chosenArea.flatMap { id in areas.first { $0.id == id }?.displayName }
        case .project:
            if case .unchosen = details.project, let name = parsed.project { return name }
            return project(known).flatMap { id in known.projects.first { $0.id == id }?.displayTitle }
        case .fromMeeting:
            return fromMeeting.flatMap { id in meetings.first { $0.id == id }?.displayTitle }
        case .raiseAt:
            let names = raiseAt(known).compactMap { id in meetings.first { $0.id == id }?.displayTitle }
            return names.isEmpty ? nil : names.joined(separator: ", ")
        case .scheduled:
            return details.scheduled.or(parsed.scheduledDate, else: defaults.scheduled).map(CaptureDraft.format)
        case .due:
            return details.due.or(parsed.dueDate, else: defaults.due).map(CaptureDraft.format)
        case .repeats:
            return repeats(known).flatMap { CaptureParser.repeatRule($0, today: model.today)?.label }
        case .contexts:
            let names = chosenContexts(known).compactMap { id in contexts.first { $0.id == id }?.name }
            return names.isEmpty ? nil : names.joined(separator: ", ")
        case .timeEstimate:
            return timeEstimate?.longName
        case .energy:
            return energy?.name
        default:
            return nil
        }
    }

    /// A day's editor, or the field naming someone new for Waiting For or For.
    @ViewBuilder private func editor(_ field: ItemField, known: Known) -> some View {
        let parsed = known.parsed
        let defaults = draft.defaults
        switch field {
        case .scheduled:
            DayEditor(day: draft.details.scheduled.or(parsed.scheduledDate, else: defaults.scheduled)) { draft.details.scheduled = .chosen($0) }
        case .due:
            DayEditor(day: draft.details.due.or(parsed.dueDate, else: defaults.due)) { draft.details.due = .chosen($0) }
        case .waitingFor:
            WaitingForEditor { name in
                if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.details.waitingFor = .chosen(name) }
            }
            .onDisappear { namingPerson = nil }
        case .promisedTo:
            let chosen = promisedTo
            WaitingForEditor { name in
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !chosen.contains(where: { $0.lowercased() == name.lowercased() }) else { return }
                draft.details.promisedTo = .chosen(chosen + [name])
            }
            .onDisappear { namingPerson = nil }
        default:
            EmptyView()
        }
    }

    /// The choices for a detail chosen from a list, each ticked while it's what the item will
    /// have; Waiting For and For end with New Person…, which names someone in a popover.
    private func choices(_ field: ItemField, known: Known) -> Choices {
        switch field {
        case .area:
            let area = chosenArea
            return Choices(
                [choice("None", area == nil) { $0.area = .chosen(nil) }]
                    + areas.map { each in choice(each.displayName, area == each.id) { $0.area = .chosen(each.id) } })
        case .project:
            let project = project(known)
            return Choices(
                [choice("None", project == nil) { $0.project = .chosen(nil) }]
                    + known.projects.map { each in choice(each.displayTitle, project == each.id) { $0.project = .chosen(each.id) } })
        case .fromMeeting:
            let meeting = fromMeeting
            return Choices(
                [choice("None", meeting == nil) { $0.fromMeeting = .chosen(nil) }]
                    + meetings.map { each in choice(each.displayTitle, meeting == each.id) { $0.fromMeeting = .chosen(each.id) } })
        case .raiseAt:
            let chosen = raiseAt(known)
            guard !meetings.isEmpty else { return Choices.noMeetings }
            return Choices(
                meetings.map { meeting in
                    let has = chosen.contains(meeting.id)
                    return choice(meeting.displayTitle, has) { details in
                        details.raiseAt = .chosen(has ? chosen.filter { $0 != meeting.id } : chosen + [meeting.id])
                    }
                })
        case .repeats:
            let repeats = repeats(known)
            return Choices(
                [choice("None", repeats == nil) { $0.repeats = .chosen(nil) }]
                    + Self.repeats.compactMap { phrase in
                        CaptureParser.repeatRule(phrase, today: model.today).map { rule in
                            choice(rule.label, repeats == phrase) { $0.repeats = .chosen(phrase) }
                        }
                    })
        case .contexts:
            let chosen = chosenContexts(known)
            return Choices(
                contexts.filter { !$0.isHidden }.map { context in
                    let has = chosen.contains(context.id)
                    return choice(context.name, has) { details in
                        details.contexts = .chosen(has ? chosen.filter { $0 != context.id } : chosen + [context.id])
                    }
                })
        case .timeEstimate:
            return Choices(
                [choice("None", timeEstimate == nil) { $0.timeEstimate = .chosen(nil) }]
                    + TimeEstimate.allCases.map { time in choice(time.longName, timeEstimate == time) { $0.timeEstimate = .chosen(time) } })
        case .energy:
            return Choices(
                [choice("None", self.energy == nil) { $0.energy = .chosen(nil) }]
                    + Energy.allCases.map { energy in choice(energy.name, self.energy == energy) { $0.energy = .chosen(energy) } })
        case .waitingFor:
            let chosen = waitingFor
            return Choices(
                [choice("None", chosen.isEmpty) { $0.waitingFor = .chosen(nil) }]
                    + WaitingList.people(openItems).map { person in choice(person, chosen == person) { $0.waitingFor = .chosen(person) } },
                new: naming(.waitingFor))
        case .promisedTo:
            let chosen = promisedTo
            return Choices(
                WaitingList.people(openItems).map { person in
                    let has = chosen.contains { $0.lowercased() == person.lowercased() }
                    return choice(person, has) { details in
                        details.promisedTo = .chosen(has ? chosen.filter { $0.lowercased() != person.lowercased() } : chosen + [person])
                    }
                }, new: naming(.promisedTo))
        default:
            return Choices([])
        }
    }

    /// New Person…, which names someone for `field` in a popover once the menu has closed.
    private func naming(_ field: ItemField) -> Choices.Choice {
        Choices.Choice(field.newTitle, isOn: false) {
            namingPerson = field
            Task { editing = field }
        }
    }

    private func choice(_ name: String, _ isOn: Bool, _ set: @escaping (inout CaptureDetails) -> Void) -> Choices.Choice {
        Choices.Choice(name, isOn: isOn) { set(&draft.details) }
    }

    /// The defaults Settings gives new items, for the details nothing else chooses.
    private var settingsDefaults: DetailValues { RequiredDetails.current(in: model.context).defaults }

    /// The area chosen, or else the defaults', or else the lists' area, or else the one Settings
    /// gives.
    private var chosenArea: UUID? {
        draft.details.area.over(draft.defaults.area).or(model.area ?? settingsDefaults.area)
    }

    /// The task chosen to go under, or else the one the first line's tokens name, or else the
    /// defaults'.
    private func project(_ known: Known) -> UUID? {
        switch draft.details.project {
        case .unchosen:
            known.parsed.project.flatMap { name in known.projects.first { $0.title == name }?.id } ?? draft.defaults.project.or(nil)
        case .chosen(let id): id
        }
    }

    /// The meetings chosen to raise it at, or else those the first line's tokens name, or else
    /// the defaults'.
    private func raiseAt(_ known: Known) -> [UUID] {
        let named = known.parsed.meetings.compactMap { name in meetings.first { $0.title == name }?.id }
        return draft.details.raiseAt.or(named.isEmpty ? nil : named, else: draft.defaults.raiseAt) ?? []
    }

    /// The repeat chosen, or else the one the first line's tokens name, or else the defaults'.
    private func repeats(_ known: Known) -> String? {
        draft.details.repeats.or(known.parsed.repeatText, else: draft.defaults.repeats)
    }

    /// The contexts chosen, or else those the first line's tokens name, or else the defaults', or
    /// else those Settings gives.
    private func chosenContexts(_ known: Known) -> [UUID] {
        let named = known.parsed.contexts.compactMap { name in contexts.first { $0.name == name }?.id }
        return draft.details.contexts.or(named.isEmpty ? draft.defaults.contexts.or(settingsDefaults.contexts) : named) ?? []
    }

    /// Who it's for: the people chosen, or else the defaults', or else those Settings gives.
    private var promisedTo: [String] {
        draft.details.promisedTo.over(draft.defaults.promisedTo).or(settingsDefaults.promisedTo) ?? []
    }

    /// Who it's waiting for: the name chosen, or else the defaults'.
    private var waitingFor: String {
        draft.details.waitingFor.or(nil, else: draft.defaults.waitingFor) ?? ""
    }

    private var timeEstimate: TimeEstimate? {
        draft.details.timeEstimate.over(draft.defaults.timeEstimate).or(settingsDefaults.timeEstimate)
    }

    private var energy: Energy? {
        draft.details.energy.over(draft.defaults.energy).or(settingsDefaults.energy)
    }

    /// The meeting chosen for it to come from.
    private var fromMeeting: UUID? { draft.details.fromMeeting.or(nil, else: draft.defaults.fromMeeting) }

    /// The meetings a new item can be raised at, by title.
    private var meetings: [Item] {
        openItems.filter(\.isMeeting).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The items a new item can go under, by title: open tasks and notes with subtasks, in
    /// Tasks, on Someday or in Notes, and the task the defaults put it under.
    private var projects: [Item] {
        let under = draft.defaults.project.or(nil)
        return openItems.filter { $0.id == under || ($0.takesSubtasks && [.action, .someday, .reference].contains($0.bucket)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

}

/// A new name for someone an item's waiting for or is for, typed and kept on Return or when it
/// closes.
private struct WaitingForEditor: View {
    let save: (String) -> Void
    @State private var typed = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TextField("Name", text: $typed)
            .textFieldStyle(.roundedBorder)
            .frame(width: 220)
            .padding()
            .onSubmit { dismiss() }
            .onDisappear { save(typed) }
    }
}
