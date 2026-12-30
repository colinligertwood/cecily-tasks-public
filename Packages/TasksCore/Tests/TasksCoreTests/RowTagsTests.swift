import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// Which details a row shows, and what its tags say.
@MainActor
struct RowTagsTests {
    let context: ModelContext
    let today = LocalDate(2026, 11, 6)

    init() throws {
        context = try .inMemory()
    }

    func item(_ title: String, _ bucket: Bucket = .action) -> Item {
        let item = Item(title: title, bucket: bucket)
        context.insert(item)
        return item
    }

    func fields(
        _ item: Item, showsEmpty: Bool = false, inList: Bool = true, under: Item? = nil, showsHidden: Bool = false, narrowedToArea: Bool = false
    ) -> [ItemField] {
        RowTags.fields(
            of: ItemDetails(item: item, today: today), showsEmpty: showsEmpty, inList: inList,
            nestedUnder: under.map { ItemDetails(item: $0, today: today) }, showsHidden: showsHidden, narrowedToArea: narrowedToArea)
    }

    @Test func aRowShowsOnlyTheDetailsThatAreSetInTheRowsOrder() {
        let call = item("Call the builder")
        call.setEnergy(.low)
        call.setDay(today.adding(days: 1), for: .due)
        #expect(fields(call) == [.due, .energy])
    }

    @Test func anOverdueDayIsMarkedAndSaidInWords() throws {
        let call = item("Call the builder")
        let yesterday = today.adding(days: -1)
        call.setDay(yesterday, for: .due)
        let tag = try #require(ItemDetails(item: call, today: today).tags(.due).first)
        #expect(tag.isOverdue)
        #expect(tag.symbol == "flag.fill", "an overdue day has a symbol of its own")
        #expect(tag.text == CaptureDraft.format(yesterday))
        #expect(tag.spoken == "due " + CaptureDraft.format(yesterday))
    }

    /// Days from today, and whether a row's due flag is filled and marks the day as today.
    @Test(arguments: [(-2, true, false), (0, true, true), (1, false, false)])
    func aRowsDueFlagIsFilledFromItsDay(days: Int, isFilled: Bool, isToday: Bool) throws {
        let call = item("Call the builder")
        call.setDay(today.adding(days: days), for: .due)
        let tag = try #require(ItemDetails(item: call, today: today).rowTags(.due).first)
        #expect(tag.symbol == (isFilled ? "flag.fill" : "flag"))
        #expect(tag.isDueToday == isToday && tag.isOverdue == (days < 0))
    }

    @Test func hideUntilShowsInAListOnlyWhileHiddenItemsAreShown() {
        let call = item("Call the builder")
        call.setDay(today.adding(days: 3), for: .hideUntil)
        #expect(fields(call).isEmpty)
        #expect(fields(call, showsHidden: true) == [.hideUntil])
        #expect(fields(call, inList: false) == [.hideUntil])
    }

    @Test func theAreaIsLeftOutWhileTheListsAreNarrowedToOne() {
        let call = item("Call the builder")
        let home = Area(name: "Home")
        context.insert(home)
        call.area = home
        #expect(fields(call) == [.area])
        #expect(fields(call, narrowedToArea: true).isEmpty)
    }

    @Test func aSubtaskLeavesOutItsTaskAndWhatItSharesWithIt() {
        let task = item("Kitchen refit")
        let step = item("Order the tiles")
        step.parent = task
        task.setEnergy(.high)
        step.setEnergy(.high)
        step.setDay(today, for: .due)
        #expect(fields(step).contains(.project))
        #expect(fields(step, under: task) == [.due])
    }

    @Test func anEventTagNamesItsSeriesWhenItsKnown() {
        let note = item("Weekly sync", .reference)
        note.calendarEventID = "series-1"
        #expect(ItemDetails(item: note, today: today, eventTitle: "Team sync").tags(.meeting).map(\.text) == ["Team sync"])
        #expect(ItemDetails(item: note, today: today).tags(.meeting).map(\.text) == ["Calendar Event"])
        #expect(ItemDetails(item: note, today: today, eventTitle: "").tags(.meeting).map(\.text) == ["Untitled"])
    }

    @Test(arguments: [(1, "Yesterday"), (3, "3 days ago")])
    func aRowSaysHowLongAgoADatePassed(days: Int, words: String) {
        let task = item("Task")
        task.setDay(today.adding(days: -days), for: .due)
        task.setDay(today.adding(days: -days), for: .scheduled)
        let details = ItemDetails(item: task, today: today)
        #expect(details.rowTags(.due).first?.text == words)
        #expect(details.rowTags(.due).first?.isOverdue == true)
        #expect(details.rowTags(.scheduled).first?.text == words)
        #expect(details.rowTags(.scheduled).first?.isLate == true)
        #expect(details.tags(.due).first?.text == CaptureDraft.format(today.adding(days: -days)), "elsewhere it's the date")
    }

    /// Days from today and how a row says them: in words, by weekday, or by month and day.
    @Test(arguments: [(0, "Today"), (-1, "Yesterday"), (1, "weekday"), (6, "weekday"), (7, "month"), (-2, "month"), (60, "year")])
    func aRowSaysANearDayByItsWeekday(_ days: Int, _ form: String) {
        let day = today.adding(days: days)
        let date = day.date(in: .current, hour: 12)
        let expected =
            switch form {
            case "weekday": date.formatted(.dateTime.weekday(.abbreviated))
            case "month": date.formatted(.dateTime.month(.abbreviated).day())
            case "year": date.formatted(.dateTime.month(.abbreviated).day().year())
            default: form
            }
        #expect(ItemDetails.near(day, today: today) == expected)
    }

    /// A near day is named for the day itself, in a calendar whatever its time zone.
    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago", "Europe/London"])
    func aNearDayIsNamedInItsCalendar(_ zone: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        for days in [1, 3, 6, 9] {
            let day = today.adding(days: days)
            let style = Date.FormatStyle(calendar: utc, timeZone: .gmt)
            let date = day.date(in: utc, hour: 12)
            let expected = days < 7 ? date.formatted(style.weekday(.abbreviated)) : date.formatted(style.month(.abbreviated).day())
            #expect(ItemDetails.near(day, today: today, calendar: calendar) == expected)
        }
    }

    @Test func aNearDayKeepsItsDateInItsHelpAndWords() throws {
        let task = item("Task")
        task.setDay(today.adding(days: 2), for: .followUp)
        let tag = try #require(ItemDetails(item: task, today: today).rowTags(.followUp).first)
        let date = CaptureDraft.format(today.adding(days: 2))
        #expect(tag.text == ItemDetails.near(today.adding(days: 2), today: today))
        #expect(tag.help == "Follow up " + date && tag.spoken == "follow up " + date)
    }

    @Test func aRowsValueHoldsWhatItShows() {
        let task = item("")
        task.body = "Ask about the **frame**"
        task.setDay(today, for: .due)
        let row = RowValue(ItemDetails(item: task, today: today), showsHidden: false, narrowedToArea: false)
        #expect(row.id == task.id)
        #expect(row.title == "Untitled" && row.isUntitled)
        #expect(row.details.map(\.field) == [.due])
        #expect(row.details.first?.tags.first?.text == "Today")
        #expect(row.excerpt.isEmpty, "a list row leaves out its notes")
        #expect(!row.isDone && row.takesDone)
    }
}
