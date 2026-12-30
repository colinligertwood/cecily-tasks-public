import Foundation
import Testing

@testable import TasksCore

struct JournalWordsTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    let words = JournalWords(year: 2026, calendar: Self.calendar, locale: Locale(identifier: "en_US"))

    static func day(_ day: Int, _ month: Int = 11, _ year: Int = 2026) -> JournalValue { JournalValue(day: LocalDate(year, month, day)) }
    static func text(_ text: String) -> JournalValue { JournalValue(text: text) }
    static func texts(_ texts: [String]) -> JournalValue { JournalValue(texts: texts) }

    /// A change, what it set and was, and what it says.
    nonisolated static let cases: [(ItemDay.Change, JournalChange?, String)] = [
        (.made, JournalChange(now: text("inbox")), "Added to the Inbox."),
        (.made, JournalChange(now: text("action")), "Added to Tasks."),
        (.made, nil, "Added."),
        (.list, JournalChange(now: text("waiting"), was: text("action")), "Moved to Waiting, from Tasks."),
        (.list, JournalChange(now: text("trash")), "Moved to the Trash."),
        (
            .title, JournalChange(now: text("Call the dentist about Thursday"), was: text("Call the dentist")),
            "Renamed from “Call the dentist” to “Call the dentist about Thursday”."
        ),
        (.title, JournalChange(now: text("Call the dentist")), "Renamed “Call the dentist”."),
        (.area, JournalChange(now: text("Health"), was: text("Home")), "Area: Health, was Home."),
        (.area, JournalChange(now: .cleared, was: text("Home")), "Area taken off."),
        (.task, JournalChange(now: text("Kitchen refitted")), "Moved under “Kitchen refitted”."),
        (.task, JournalChange(now: .cleared, was: text("Kitchen refitted")), "Taken out of “Kitchen refitted”."),
        (.contexts, JournalChange(now: texts(["Calls", "Errands", "Home"])), "Contexts: Calls, Errands, and Home."),
        (.contexts, JournalChange(now: texts(["Calls"]), was: texts(["Calls", "Errands"])), "Contexts: Calls, was Calls and Errands."),
        (.contexts, JournalChange(now: .cleared), "Contexts taken off."),
        (.scheduled, JournalChange(now: day(13)), "Scheduled for Friday, November 13."),
        (.scheduled, JournalChange(now: .cleared, was: day(13)), "No longer scheduled."),
        (.due, JournalChange(now: day(13), was: day(16)), "Due Friday, November 13, was Monday, November 16."),
        (.due, JournalChange(now: day(4, 1, 2027)), "Due Monday, January 4, 2027."),
        (.due, JournalChange(now: day(13), was: .cleared), "Due Friday, November 13."),
        (.due, JournalChange(now: day(13), was: day(13)), "Due Friday, November 13."),
        (.due, JournalChange(now: .cleared), "No longer due."),
        (.hideUntil, JournalChange(now: day(1, 12)), "Hidden until Tuesday, December 1."),
        (.hideUntil, JournalChange(now: .cleared), "No longer hidden."),
        (.followUp, JournalChange(now: day(13)), "Follow up on Friday, November 13."),
        (.followUp, JournalChange(now: .cleared), "Follow-up taken off."),
        (.waitingFor, JournalChange(now: text("Sam"), was: text("Priya")), "Waiting for Sam, was Priya."),
        (.waitingFor, JournalChange(now: .cleared), "No longer waiting."),
        (.promisedTo, JournalChange(now: texts(["Priya", "Sam"])), "Promised to Priya and Sam."),
        (.promisedTo, JournalChange(now: .cleared), "No longer promised to anyone."),
        (.time, JournalChange(now: text("15m"), was: text("5m")), "Time: 15 min, was 5 min."),
        (.time, JournalChange(now: .cleared), "Time taken off."),
        (.energy, JournalChange(now: text("low")), "Energy: Low."),
        (.energy, JournalChange(now: .cleared), "Energy taken off."),
        (.repeats, JournalChange(now: JournalValue(rule: RepeatRule(.afterCompletion(value: 6, unit: .month)))), "Repeats: 6 months after done."),
        (.repeats, JournalChange(now: .cleared), "No longer repeats."),
        (.oneAtATime, JournalChange(now: JournalValue(flag: true)), "One at a time."),
        (.oneAtATime, JournalChange(now: JournalValue(flag: false)), "No longer one at a time."),
        (.raiseAt, JournalChange(now: texts(["Team meeting"])), "To raise at Team meeting."),
        (.raiseAt, JournalChange(now: .cleared), "No longer to raise at a meeting."),
        (.event, JournalChange(now: JournalValue(flag: true)), "Linked to an event."),
        (.event, JournalChange(now: JournalValue(flag: false)), "No longer linked to an event."),
        (.attachments, JournalChange(now: texts(["tooth.png"])), "Attachments: tooth.png."),
        (.attachments, JournalChange(now: .cleared), "Attachments taken off."),
        (.raised, JournalChange(now: JournalValue(texts: ["Team meeting"], flag: true)), "Raised at Team meeting."),
        (.raised, JournalChange(now: JournalValue(texts: ["Team meeting"], flag: false)), "No longer raised at Team meeting."),
        (.raised, nil, "Raised at a meeting."),
        (.due, nil, "Due date changed."),
        (.notes, nil, "Notes edited."),
        (.done, nil, "Done."),
        (.reopened, nil, "Opened again."),
        (.dropped, nil, "Dropped."),
        (.trashed, nil, "Moved to the Trash."),
        (.putBack, nil, "Put back."),
        (.deleted, nil, "Deleted for good."),
    ]

    @Test(arguments: cases)
    func aChangeSaysWhatItSet(_ change: ItemDay.Change, _ value: JournalChange?, _ said: String) {
        #expect(words.sentence(change, value) == said)
    }

    @Test func aScheduledTimeIsSaid() {
        let time = LocalDate(2026, 11, 13).date(in: Self.calendar, hour: 9, minute: 30)
        let said = words.sentence(.scheduled, JournalChange(now: JournalValue(day: LocalDate(2026, 11, 13), time: time)))
        #expect(said.hasPrefix("Scheduled for Friday, November 13 at 9:30"))
    }

    @Test func aLineSaysEachChangeButItsPlaceAndTheListItWasMadeIn() {
        let said = words.sentences(
            [.made, .list, .order, .subtasks, .due],
            [.made: JournalChange(now: Self.text("inbox")), .list: JournalChange(now: Self.text("inbox")), .due: JournalChange(now: Self.day(13))])
        #expect(said == ["Added to the Inbox.", "Due Friday, November 13."])
    }

    @Test(arguments: [
        (["- [ ] Go to the shops", "\t- [ ] Light shade", "- [ ] Pick up jeans"], "- [ ] Go to the shops\n\t- [ ] Light shade\n- [ ] Pick up jeans"),
        (["\t- [ ] Light shade", "\t- [ ] Hanging light"], "- [ ] Light shade\n- [ ] Hanging light"),
        (["    **Bold**", "", "      and more"], "**Bold**\n\n  and more"),
        (["\t- one", "  - two"], "\t- one\n  - two"),
        (["Plain line"], "Plain line"),
        ([], ""),
    ])
    func linesAddedToTheNotesLoseTheIndentTheyShare(_ lines: [String], _ expected: String) {
        #expect(JournalWords.quoted(lines) == expected)
    }
}
