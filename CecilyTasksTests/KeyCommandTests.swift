import SwiftUI
import TasksCore
import Testing

@testable import CecilyTasks

/// The keyboard's commands: one key each, every shortcut in a job holding the job's keys, and the
/// card showing the key tapped.
@MainActor
struct KeyCommandTests {
    @Test func noKeyIsUsedTwice() {
        let chords = KeyCommand.all.compactMap(\.chord).map(KeyCommand.label)
        #expect(Set(chords).count == chords.count)
        let bare = KeyCommand.all.compactMap(\.bare)
        #expect(Set(bare).count == bare.count)
        #expect(Set(KeyCommand.all.map(\.id)).count == KeyCommand.all.count)
    }

    @Test func everyShortcutInAJobHoldsItsKeys() {
        for command in KeyCommand.all {
            guard let held = command.job.held else { continue }
            #expect(command.chord?.modifiers == held, "\(command.name)")
        }
    }

    @Test func everyCommandHasAKey() {
        for command in KeyCommand.all {
            #expect(!command.keys.isEmpty, "\(command.name)")
        }
    }

    /// Each case is a command's ID, the keys its row on the card shows under its job's held keys,
    /// and what VoiceOver reads for the row.
    @Test(
        arguments: [
            ("detail-Hide Until", ["H"], "Shift Command H, Hide Until"),
            ("to-action", ["4"], "Control Command 4, Tasks"),
            ("inspector", ["I"], "Option Command I, Show Inspector"),
            ("newItem", ["⌘", "N"], "Command N, New Item"),
            ("trash", ["⌫"], "Delete, Move to Trash"),
            ("go-Inbox", ["3"], "Command 3, Inbox"),
            ("arrange-up", ["↑", "↓"], "Control Command Up Down, Move Up or Down"),
            ("column-left", ["[", "]"], "Control Command Left Bracket Right Bracket, Move Between Columns"),
            ("detail-Time", ["T"], "Shift Command T, Time"),
            ("detail-Energy", ["Y"], "Shift Command Y, Energy"),
            ("detail-For", ["O"], "Shift Command O, For"),
        ] as [(String, [String], String)])
    func theCardShowsTheKeyTappedAndVoiceOverReadsTheWholeChord(id: String, tapped: [String], spoken: String) throws {
        let command = try #require(KeyCommand.all.first { $0.id == id })
        #expect(command.tapped == tapped)
        #expect(command.spoken == spoken)
    }

    @Test func chordsAsShown() {
        #expect(KeyCommand.label(KeyboardShortcut("n", modifiers: [.command, .shift])) == "⇧⌘N")
        #expect(KeyCommand.label(KeyboardShortcut("i", modifiers: [.command, .option])) == "⌥⌘I")
        #expect(KeyCommand.label(KeyboardShortcut(.return, modifiers: .command)) == "⌘↩")
    }

    @Test func onlyDeleteWorksOnItsOwn() {
        #expect(KeyCommand.all.filter { $0.bare != nil }.map(\.id) == [KeyCommand.trash.id])
        #expect(KeyCommand.trash.bare == KeyCommand.deleteKey && KeyCommand.trash.action == .trash)
    }

    @Test func theListsNumbersFollowTheSidebar() {
        #expect(KeyCommand.lists.map(\.page) == Page.allCases.filter { $0 != .overview })
        #expect(KeyCommand.lists.first?.page == .agenda)
        #expect(KeyCommand.lists.compactMap(\.chord).map(KeyCommand.label) == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6", "⌘7", "⌘8", "⌘9"])
    }

    @Test(arguments: [
        ("to-waiting", Page.waiting), ("to-inbox", .inbox), ("to-action", .actions), ("to-someday", .someday), ("to-reference", .reference),
    ])
    func movingToAListIsControlAndTheKeyThatGoesThere(id: String, page: Page) throws {
        let move = try #require(KeyCommand.all.first { $0.id == id }?.chord)
        let go = try #require(KeyCommand.lists.first { $0.page == page }?.chord)
        #expect(KeyCommand.label(move) == "⌃" + KeyCommand.label(go))
    }

    /// Each case is the ID of a command for arranging rows or moving them to a list, its chord,
    /// what it does, and whether the card has a row of its own for it.
    @Test(
        arguments: [
            ("arrange-up", "⌃⌘↑", .arrange(.up), true),
            ("arrange-down", "⌃⌘↓", .arrange(.down), false),
            ("arrange-intoAbove", "⌃⌘→", .arrange(.intoAbove), true),
            ("arrange-outOfTask", "⌃⌘←", .arrange(.outOfTask), true),
            ("to-waiting", "⌃⌘2", .move(.waiting), true),
            ("to-inbox", "⌃⌘3", .move(.inbox), true),
            ("to-action", "⌃⌘4", .move(.action), true),
            ("to-someday", "⌃⌘5", .move(.someday), true),
            ("to-reference", "⌃⌘6", .move(.reference), true),
        ] as [(String, String, ItemAction, Bool)])
    func arrangingAndMovingAreControlCommandAndAnArrowOrANumber(id: String, chord: String, action: ItemAction, onCard: Bool) throws {
        let command = try #require(KeyCommand.all.first { $0.id == id })
        #expect(command.chord.map(KeyCommand.label) == chord)
        #expect(command.action == action)
        #expect(KeyCommand.onCard.contains { $0.id == id } == onCard)
    }

    @Test func theCardsColumnsHoldEveryCommandButTheStandardsOnceInOrder() {
        #expect(!KeyCommand.onCard.contains { $0.job == .standard }, "the Mac's standard keys aren't listed")
        #expect(KeyCard.jobs.flatMap { job in KeyCommand.onCard.filter { $0.job == job } }.map(\.id) == KeyCommand.onCard.map(\.id))
    }

    @Test func detailsFollowTheInspector() {
        let details = KeyCommand.all.filter { $0.job == .details }.compactMap(\.detail)
        #expect(
            details == [
                .title, .field(.due), .field(.scheduled), .field(.followUp), .field(.repeats), .field(.hideUntil), .field(.waitingFor),
                .field(.promisedTo), .field(.contexts), .field(.timeEstimate), .field(.energy), .list, .field(.area), .field(.project),
                .field(.raiseAt),
            ])
    }
}
