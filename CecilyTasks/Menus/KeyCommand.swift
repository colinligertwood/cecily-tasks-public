import SwiftUI
import TasksCore

/// A command's one key, its job, and where the cheat card lists it: a chord, shown beside its menu
/// item; a key typed on its own in a list (Delete); or keys the system handles itself, shown on
/// the card only. Every key the app answers is here, so the menus, the lists and the card can't
/// disagree.
struct KeyCommand: Identifiable {
    /// The card's columns: four jobs, each of whose shortcuts holds the same keys, and the Mac's
    /// standards apart.
    enum Job: String, CaseIterable, Identifiable {
        case navigate = "Navigate"
        case details = "Details"
        case organize = "Organize"
        case view = "View"
        case standard = "Mac Standards"

        var id: Self { self }

        /// The keys every shortcut in the job holds; nil for the Mac's standards, which differ.
        var held: EventModifiers? {
            switch self {
            case .standard: nil
            case .navigate: .command
            case .details: [.shift, .command]
            case .organize: [.control, .command]
            case .view: [.option, .command]
            }
        }
    }

    let id: String
    let name: String
    let job: Job
    /// Its place among its job's groups, which the card separates with a gap.
    var group = 0
    /// The characters the key types, for a key pressed on its own in a list.
    var bare: String?
    var chord: KeyboardShortcut?
    /// The keys the system handles itself, as the card shows them, one per key cap: ["↩"].
    var systemKeys: [String]?
    /// What it does to the items it acts on, for the Item menu's commands.
    var action: ItemAction?
    /// The list it goes to.
    var page: Page?
    /// The detail whose editor it opens.
    var detail: DetailRequest?
    /// The keys the card shows in place of the chord's, for a row that stands for several
    /// commands: ["1–9"], or ["↑", "↓"].
    var shownKeys: [String]?
    /// Whether the card has a row of its own for it, rather than sharing another's or being a key
    /// every Mac app has.
    var isOnCard = true

    /// All its keys, as the card shows them, one per key cap.
    var keys: [String] {
        if let chord { return Self.caps(chord.modifiers) + (shownKeys ?? [Self.cap(chord.key)]) }
        if let bare { return Self.caps(bare) }
        return systemKeys ?? []
    }

    /// The key tapped, as the card shows it under its job's held keys: the chord without them,
    /// or all its keys when the job holds none.
    var tapped: [String] {
        guard let chord, let held = job.held, chord.modifiers == held else { return keys }
        return shownKeys ?? [Self.cap(chord.key)]
    }

    /// Its keys in words, then its name, as VoiceOver reads its row: "Shift Command H, Hide until".
    var spoken: String {
        keys.map { Self.spokenNames[$0] ?? $0 }.joined(separator: " ") + ", " + name
    }

    /// A key typed on its own: "⌫" for Delete.
    static func caps(_ bare: String) -> [String] {
        bare == deleteKey ? ["⌫"] : [bare.uppercased()]
    }

    /// A chord's caps, its modifiers in the Mac's order and then its key: "⇧", "⌘" and "N".
    static func caps(_ chord: KeyboardShortcut) -> [String] {
        caps(chord.modifiers) + [cap(chord.key)]
    }

    /// Modifier keys' caps, in the Mac's order: "⌃", "⌥", "⇧", "⌘".
    static func caps(_ modifiers: EventModifiers) -> [String] {
        var caps: [String] = []
        if modifiers.contains(.control) { caps.append("⌃") }
        if modifiers.contains(.option) { caps.append("⌥") }
        if modifiers.contains(.shift) { caps.append("⇧") }
        if modifiers.contains(.command) { caps.append("⌘") }
        return caps
    }

    private static func cap(_ key: KeyEquivalent) -> String {
        switch key {
        case .return: "↩"
        case .delete: "⌫"
        case .escape: "esc"
        case .space: "Space"
        case .upArrow: "↑"
        case .downArrow: "↓"
        case .leftArrow: "←"
        case .rightArrow: "→"
        default: String(key.character).uppercased()
        }
    }

    static func label(_ chord: KeyboardShortcut) -> String { caps(chord).joined() }

    /// What the modifier keys' symbols stand for, as the card's legend shows them.
    static let legend: [(symbol: String, name: String)] = [("⌘", "Command"), ("⇧", "Shift"), ("⌥", "Option"), ("⌃", "Control")]

    /// Every symbol on the card in words, for VoiceOver.
    static let spokenNames: [String: String] = Dictionary(uniqueKeysWithValues: legend.map { ($0.symbol, $0.name) }).merging([
        "↩": "Return", "⌫": "Delete", "esc": "Escape", "↑": "Up", "↓": "Down", "←": "Left", "→": "Right", "[": "Left Bracket",
        "]": "Right Bracket",
    ]) { first, _ in first }

    /// The command that opens `request`'s editor.
    static func opening(_ request: DetailRequest) -> KeyCommand? {
        all.first { $0.detail == request }
    }

    /// The commands that open a detail's editor, in their groups, as the menus have them.
    static let details: [[KeyCommand]] = {
        let details = all.filter { $0.detail != nil }
        return Set(details.map(\.group)).sorted().map { group in details.filter { $0.group == group } }
    }()

    /// What it's called in a menu: a detail's name, with an ellipsis when it opens choices.
    var menuTitle: String { detail == nil || detail == .title ? name : name + "…" }

    /// The commands the card lists, in its order.
    static var onCard: [KeyCommand] { all.filter(\.isOnCard) }
}

extension KeyCommand {
    /// The pages in the sidebar, by their number: ⌘1 for Agenda, the first, to ⌘9; a page after the
    /// ninth has no key.
    static let lists: [KeyCommand] = Page.inSidebar.enumerated().map { index, page in
        KeyCommand(
            id: "go-\(page.rawValue)", name: page.rawValue, job: .navigate,
            chord: index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil, page: page)
    }

    static let title = detail("Title", .title, "e", group: 0)
    static let due = detail(.due, "d", group: 1)
    static let scheduled = detail(.scheduled, "s", group: 1)
    static let followUp = detail(.followUp, "f", group: 1)
    static let repeats = detail(.repeats, "r", group: 1)
    static let hideUntil = detail(.hideUntil, "h", group: 1)
    static let waitingFor = detail(.waitingFor, "p", group: 2)
    static let promisedTo = detail(.promisedTo, "o", group: 2)
    static let contexts = detail(.contexts, "k", group: 3)
    static let time = detail(.timeEstimate, "t", group: 3)
    static let energy = detail(.energy, "y", group: 3)
    static let list = detail("List", .list, "l", group: 4)
    static let area = detail(.area, "a", group: 4)
    static let task = detail(.project, "u", group: 4)
    static let raiseAt = detail(.raiseAt, "m", group: 4)

    /// A detail's editor, named as the inspector names it.
    private static func detail(_ field: ItemField, _ letter: Character, group: Int) -> KeyCommand {
        detail(field.placeholder, .field(field), letter, group: group)
    }

    /// A detail's editor: ⇧⌘ and a letter.
    private static func detail(_ name: String, _ request: DetailRequest, _ letter: Character, group: Int) -> KeyCommand {
        KeyCommand(
            id: "detail-\(name)", name: name, job: .details, group: group,
            chord: KeyboardShortcut(KeyEquivalent(letter), modifiers: [.shift, .command]),
            detail: request)
    }
    static let newSubtask = KeyCommand(
        id: "newSubtask", name: "New Subtask", job: .details, group: 5, chord: KeyboardShortcut("n", modifiers: [.shift, .command]))

    /// Moving to a list: ⌃⌘ and the list's number in the sidebar, as ⌘ and it go there, with the
    /// Overview on or off.
    static var toWaiting: KeyCommand { move(.waiting, page: .waiting) }
    static var toInbox: KeyCommand { move(.inbox, page: .inbox) }
    static var toActions: KeyCommand { move(.action, page: .actions) }
    static var toSomeday: KeyCommand { move(.someday, page: .someday) }
    static var toReference: KeyCommand { move(.reference, page: .reference) }
    static let today = KeyCommand(
        id: "today", name: "Schedule for Today", job: .organize, group: 1, chord: KeyboardShortcut("t", modifiers: organizing), action: .today)
    static let done = KeyCommand(
        id: "done", name: "Mark as Done", job: .organize, group: 1, chord: KeyboardShortcut("k", modifiers: organizing), action: .done)
    static let moveUp = arrange("Move Up or Down", .up, .upArrow, shownKeys: ["↑", "↓"])
    static let moveDown = arrange("Move Down", .down, .downArrow, isOnCard: false)
    static let intoAbove = arrange("Move Into Task Above", .intoAbove, .rightArrow)
    static let outOfTask = arrange("Move Out of Task", .outOfTask, .leftArrow)
    /// Moving the Overview's selected tiles to the column before or after theirs: ⌃⌘[ and ⌃⌘].
    static let columnLeft = KeyCommand(
        id: "column-left", name: "Move Between Columns", job: .organize, group: 2, chord: KeyboardShortcut("[", modifiers: organizing),
        shownKeys: ["[", "]"])
    static let columnRight = KeyCommand(
        id: "column-right", name: "Move to Next Column", job: .organize, group: 2, chord: KeyboardShortcut("]", modifiers: organizing),
        isOnCard: false)

    /// The keys Organize's shortcuts hold.
    private static let organizing: EventModifiers = [.control, .command]

    /// Moving the selected rows: ⌃⌘ and an arrow.
    private static func arrange(
        _ name: String, _ move: Arrangement, _ key: KeyEquivalent, shownKeys: [String]? = nil, isOnCard: Bool = true
    ) -> KeyCommand {
        KeyCommand(
            id: "arrange-\(move)", name: name, job: .organize, group: 2, chord: KeyboardShortcut(key, modifiers: organizing),
            action: .arrange(move),
            shownKeys: shownKeys, isOnCard: isOnCard)
    }

    /// Moving to a list: ⌃⌘ with the list's number.
    /// Moving to `bucket`'s list, `page`, with ⌃⌘ and the number ⌘ goes to it with.
    private static func move(_ bucket: Bucket, page: Page) -> KeyCommand {
        let key = lists.first { $0.page == page }?.chord?.key
        return KeyCommand(
            id: "to-\(bucket.rawValue)", name: bucket.title, job: .organize,
            chord: key.map { KeyboardShortcut($0, modifiers: organizing) }, action: .move(bucket))
    }

    static let openInWindow = KeyCommand(
        id: "openInWindow", name: "Open", job: .standard, chord: KeyboardShortcut("o"), isOnCard: false)
    static let inspector = KeyCommand(
        id: "inspector", name: "Show Inspector", job: .view, chord: KeyboardShortcut("i", modifiers: [.option, .command]))
    static let subtasks = KeyCommand(id: "subtasks", name: "Show Subtasks", job: .view, chord: KeyboardShortcut("s", modifiers: [.option, .command]))
    static let goToDate = KeyCommand(
        id: "goToDate", name: "Go to Date", job: .view, chord: KeyboardShortcut("g", modifiers: [.option, .command]))

    /// What the Delete key types.
    static let deleteKey = "\u{7F}"

    static let newItem = KeyCommand(id: "newItem", name: "New Item", job: .standard, chord: KeyboardShortcut("n"), isOnCard: false)
    static let addJournalEntry = KeyCommand(
        id: "addJournalEntry", name: "New Journal Entry", job: .standard, chord: KeyboardShortcut("j"), isOnCard: false)
    static let search = KeyCommand(id: "search", name: "Search", job: .standard, chord: KeyboardShortcut("f"), isOnCard: false)
    static let sidebar = KeyCommand(
        id: "sidebar", name: "Show Sidebar", job: .standard, chord: KeyboardShortcut("s", modifiers: [.control, .command]), isOnCard: false)
    static let undo = KeyCommand(id: "undo", name: "Undo", job: .standard, systemKeys: ["⌘", "Z"], isOnCard: false)
    static let copy = KeyCommand(id: "copy", name: "Copy as Markdown", job: .standard, systemKeys: ["⌘", "C"], isOnCard: false)
    static let trash = KeyCommand(id: "trash", name: "Move to Trash", job: .standard, bare: deleteKey, action: .trash, isOnCard: false)
    static let card = KeyCommand(id: "card", name: "Keyboard Shortcuts", job: .standard, chord: KeyboardShortcut("?"), isOnCard: false)
    static let zoomIn = KeyCommand(id: "zoomIn", name: "Zoom In", job: .standard, chord: KeyboardShortcut("+"), isOnCard: false)
    static let zoomOut = KeyCommand(id: "zoomOut", name: "Zoom Out", job: .standard, chord: KeyboardShortcut("-"), isOnCard: false)
    static let actualSize = KeyCommand(id: "actualSize", name: "Actual Size", job: .standard, chord: KeyboardShortcut("0"), isOnCard: false)
    static let back = KeyCommand(id: "back", name: "Back", job: .standard, chord: KeyboardShortcut("["), isOnCard: false)
    static let findNext = KeyCommand(id: "findNext", name: "Find Next", job: .standard, chord: KeyboardShortcut("g"), isOnCard: false)
    static let findPrevious = KeyCommand(
        id: "findPrevious", name: "Find Previous", job: .standard, chord: KeyboardShortcut("g", modifiers: [.shift, .command]), isOnCard: false)
    static let useSelectionForFind = KeyCommand(
        id: "useSelectionForFind", name: "Use Selection for Find", job: .standard, chord: KeyboardShortcut("e"), isOnCard: false)

    /// In the card's order: each job's commands by group, then the Mac's standards.
    static var all: [KeyCommand] {
        lists + [
            toWaiting, toInbox, toActions, toSomeday, toReference, today, done, moveUp, moveDown, intoAbove, outOfTask, columnLeft, columnRight,
            title, due, scheduled, followUp, repeats, hideUntil, waitingFor, promisedTo, contexts, time, energy, list, area, task, raiseAt,
            newSubtask,
            inspector, openInWindow, subtasks, goToDate,
            newItem, addJournalEntry, search, sidebar, undo, copy, trash, card, zoomIn, zoomOut, actualSize, back, findNext, findPrevious,
            useSelectionForFind,
        ]
    }
}

extension View {
    /// The command's chord, when it has one.
    @ViewBuilder func keyboardShortcut(_ command: KeyCommand?) -> some View {
        if let command, let chord = command.chord { keyboardShortcut(chord) } else { self }
    }
}

/// Whether the app shows its keys beside what they do: the sidebar's caps, the inspector's chords
/// and the keys in tooltips (View ▸ Show Shortcut Hints). The menus and the key card always
/// show them.
enum KeyHints {
    static let key = "shows-key-hints"
}
