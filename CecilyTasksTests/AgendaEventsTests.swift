import AppKit
import CecilyKit
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// The days the window is on, picked in its calendar's month and shown by Agenda, and where their
/// events show: in the calendar, a single day's to scale and several days' in a list, and never in
/// Agenda's list.
@MainActor
final class AgendaEventsTests {
    let model: AppModel
    private var events: [CalendarEvent] = []
    private var window: NSWindow?
    private var calendar: CalendarColumn?
    /// The days whose events the calendar last asked for.
    private var asked: [DayRun] = []

    init() throws {
        model = try Store.open().get().model
    }

    isolated deinit {
        InFront.keyWindow = { NSApp.keyWindow }
        window?.orderOut(nil)
    }

    private static func event(_ title: String, on day: LocalDate, hour: Int, minutes: Int = 60) -> CalendarEvent {
        let start = day.date(in: .current, hour: hour)
        return CalendarEvent(
            id: title, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60), isAllDay: false, calendarID: "home",
            reach: .always, in: .current)
    }

    private var nextWeek: DayRun { AppModel.week(of: model.today.adding(days: 7)) }

    /// Agenda with the calendar at its right, which can read events when `access` says so, in a window
    /// taken as the one in front, whatever else is open, and Agenda's table.
    private func show(access: CalendarFeed.Access = .granted, height: CGFloat = 700) throws -> NSTableView {
        let events = { [weak self] in self?.events ?? [] }
        let page = AgendaPage(model: model, events: events)
        let calendar = CalendarColumn(model: model, access: { access }, events: events, read: { [weak self] in self?.asked = $0 })
        self.calendar = calendar
        let columns = NSViewController()
        columns.view = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: height))
        for (column, x, width) in [(page, 0, 880), (calendar, 880, 320)] as [(NSViewController, CGFloat, CGFloat)] {
            columns.addChild(column)
            column.view.frame = NSRect(x: x, y: 0, width: width, height: height)
            columns.view.addSubview(column.view)
        }
        let window = NSWindow(contentRect: columns.view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentViewController = columns
        InFront.keyWindow = { [weak window] in window }
        window.orderFront(nil)
        self.window = window
        return try #require(Self.first(NSTableView.self, in: page.view))
    }

    private static func first<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let found = view as? View { return found }
        return view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }

    /// The kind of each of the table's rows, an event's as what a screen reader says of it.
    private static func rows(of table: NSTableView) -> [String] {
        (0..<table.numberOfRows).map { row in
            switch table.view(atColumn: 0, row: row, makeIfNecessary: true) {
            case is HeaderCell: "heading"
            case is DayLineCell: "day"
            case let cell as EventRowCell: cell.accessibilityLabel().map { String($0.split(separator: ", ").last ?? "") } ?? ""
            default: "item"
            }
        }
    }

    /// Waits up to three seconds for the table's rows to be `rows`, and expects them to be.
    private func expect(_ rows: [String], in table: NSTableView, _ comment: Comment? = nil) async {
        for _ in 0..<60 where Self.rows(of: table) != rows {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(Self.rows(of: table) == rows, comment)
    }

    /// Waits for the page's empty screen, and expects it to say `words`.
    private func expectEmpty(_ words: EmptyWords, in table: NSTableView) async throws {
        let empty = try #require(window?.contentView.flatMap { Self.first(EmptyPageView.self, in: $0) })
        let title = try #require(Self.first(NSTextField.self, in: empty))
        await expect("the empty screen says \(words.title)") { !empty.isHidden && title.stringValue == words.title }
        #expect(table.numberOfRows == 0)
    }

    @Test func daysWithEventsAndNothingToDoSaySo() async throws {
        events = [Self.event("Review", on: nextWeek.first, hour: 9)]
        model.pick(nextWeek)
        try await expectEmpty(.nothingToDo, in: try show())
    }

    @Test func todayHasItsOwnWordsOnceItsEventsAreOver() async throws {
        events = [Self.event("Early call", on: model.today, hour: 0, minutes: 1)]
        try await expectEmpty(EmptyScreen.today.words(on: model.today), in: try show())
    }

    @Test func daysThatHavePassedSendYouToTheJournal() async throws {
        events = [Self.event("Review", on: model.today.adding(days: -2), hour: 9)]
        model.pick(DayRun(from: model.today.adding(days: -3), to: model.today.adding(days: -1)))
        try await expectEmpty(.alreadyHappened, in: try show())
    }

    // MARK: A day in the calendar

    private var tomorrow: LocalDate { model.today.adding(days: 1) }

    /// Tomorrow chosen, with two events and one item to do.
    private func showTomorrow(height: CGFloat = 700) throws -> NSTableView {
        events = [Self.event("Review", on: tomorrow, hour: 9), Self.event("Lunch", on: tomorrow, hour: 12)]
        let item = Item(title: "Call the dentist", bucket: .action)
        model.context.insert(item)
        item.setDay(tomorrow, for: .scheduled)
        model.save()
        model.pick(DayRun(tomorrow))
        return try show(height: height)
    }

    @Test func aSingleDaysEventsAreInTheCalendar() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table, "only what there is to do is in the list")
        let (view, _) = try await day(with: 2)
        let calendar = try #require(calendar)
        #expect(!view.isHidden && calendar.list.isHidden)
        #expect(view.frame.height == calendar.scrollView.contentSize.height, "the day fills what's left of the column")
        #expect(view.frame.width >= 240)
    }

    @Test func aDayTooTallForTheWindowScrolls() async throws {
        let table = try showTomorrow(height: 380)
        await expect(["heading", "item"], in: table)
        let (view, _) = try await day(with: 2)
        let calendar = try #require(calendar)
        #expect(view.frame.height == view.leastHeight)
        #expect(view.frame.height > calendar.scrollView.contentSize.height)
        #expect(calendar.grid.frame.height == MonthGridView.height, "the month doesn't give up its room")
    }

    @Test func everyPageHasTheDaysPicked() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        _ = try await day(with: 2)
        model.go(to: .inbox)
        _ = try await day(with: 2)
        #expect(model.days == DayRun(tomorrow))
        model.go(to: .agenda)
        #expect(model.days == DayRun(tomorrow), "coming back leaves them")
        model.go(to: .agenda)
        #expect(model.isOnToday, "going to Agenda from Agenda goes to today")
    }

    @Test func withoutAccessTheMonthStillPicksDays() async throws {
        events = [Self.event("Review", on: tomorrow, hour: 9)]
        _ = try show(access: .refused)
        let calendar = try #require(calendar)
        #expect(calendar.scrollView.isHidden && calendar.day.blocks.isEmpty)
        #expect(!calendar.grid.isHidden && calendar.grid.cells.allSatisfy { $0.day?.eventCount == 0 })
        calendar.grid.pick(tomorrow, extending: false)
        #expect(model.days == DayRun(tomorrow))
        let empty = try #require(calendar.view.subviews.compactMap { $0 as? EmptyPageView }.first)
        #expect(!empty.isHidden && Self.first(NSButton.self, in: empty)?.isHidden == false, "with a way to allow it")
    }

    @Test func nothingFadesOnADayThatsPassed() async throws {
        events = [Self.event("Early call", on: model.today, hour: 0, minutes: 1)]
        _ = try show()
        let (view, _) = try await day(with: 1)
        #expect(view.fades)
        model.pick(DayRun(model.today.adding(days: -1)))
        await expect("yesterday's keep their colours") { !view.fades }
        model.pick(DayRun(from: model.today.adding(days: -1), to: model.today))
        await expect("with today among them, they show how far through you are") { view.fades }
    }

    @Test func anEventStaysSelectedAsTheListsRowsChange() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        _ = try await day(with: 2)
        model.selection = [events[0].selectionID]
        let item = Item(title: "Book the ferry", bucket: .action)
        model.context.insert(item)
        item.setDay(tomorrow, for: .scheduled)
        model.save()
        await expect(["heading", "item", "item"], in: table)
        #expect(model.selection == [events[0].selectionID])
    }

    @Test func anEventThatLeavesTheCalendarIsntSelected() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        _ = try await day(with: 2)
        let row = UUID()
        model.selection = [events[0].selectionID, row]
        events.removeFirst()
        model.showMonth(of: tomorrow.adding(months: 3))
        await expect("the rest stay selected") { self.model.selection == [row] }
        #expect(model.mainWindow.calendarEvents == [events[0].selectionID])
    }

    /// The day's view, once it shows `count` blocks, and the blocks.
    private func day(with count: Int) async throws -> (view: DayView, blocks: [DayBlock]) {
        let view = try #require(calendar).day
        let blocks = { view.subviews.compactMap { $0 as? DayBlock } }
        for _ in 0..<60 where blocks().count != count { try await Task.sleep(for: .milliseconds(50)) }
        #expect(blocks().count == count)
        return (view, blocks())
    }

    /// Waits up to three seconds for `condition`, and expects it.
    private func expect(_ comment: Comment, _ condition: () -> Bool) async {
        for _ in 0..<60 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(condition(), comment)
    }

    @Test func aClickSelectsAnEventOnTheDay() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        let (view, blocks) = try await day(with: 2)
        let window = try #require(window)
        let click = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        blocks[1].mouseDown(with: click)
        #expect(model.selection == [events[1].selectionID])
        #expect(window.firstResponder === view)
        await expect("its block is drawn selected") { !blocks[0].isSelected && blocks[1].isSelected }
        #expect(model.selection == [events[1].selectionID], "the list, which hasn't its row, keeps it selected")
        table.selectRowIndexes([1], byExtendingSelection: false)
        await expect("choosing a row leaves the day") { !blocks[1].isSelected }
        view.mouseDown(with: click)
        #expect(model.selection.isEmpty, "a click between events")
    }

    @Test func theArrowsGoThroughTheDaysEvents() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        let (view, _) = try await day(with: 2)
        window?.makeFirstResponder(view)
        #expect(model.selection.isEmpty)
        /// Does a key's command, and lets the page take what it selected.
        func press(_ command: Selector) async {
            view.doCommand(by: command)
            await expect("the day has the selection") { view.selection == model.selection }
        }
        await press(#selector(NSResponder.moveDown(_:)))
        #expect(model.selection == [events[0].selectionID])
        await press(#selector(NSResponder.moveDown(_:)))
        #expect(model.selection == [events[1].selectionID])
        await press(#selector(NSResponder.moveDown(_:)))
        #expect(model.selection == [events[1].selectionID], "it stops at the last")
        await press(#selector(NSResponder.moveUp(_:)))
        #expect(model.selection == [events[0].selectionID])
        await press(#selector(NSResponder.cancelOperation(_:)))
        #expect(model.selection.isEmpty)
        let list = try #require(calendar).list
        model.pick(nextWeek)
        await expect("several days' events take the keyboard from the day's") { self.window?.firstResponder === list }
    }

    // MARK: Several days in the calendar

    /// Next week chosen, with `count` events on each of its first three days.
    private func showNextWeek(count: Int) throws -> NSTableView {
        let days = nextWeek
        events = (0..<3).flatMap { day in
            (0..<count).map { Self.event("Event \(day).\($0)", on: days.first.adding(days: day), hour: 9, minutes: 15 * ($0 + 1)) }
        }
        model.pick(days)
        return try show()
    }

    @Test func severalDaysEventsAreInEqualBlocksUnderTheirDays() async throws {
        let table = try showNextWeek(count: 2)
        let list = try #require(calendar).list
        await expect("every event has a block") { list.blocks.count == 6 }
        #expect(!list.isHidden)
        #expect(table.numberOfRows == 0, "none is in the table")
        #expect(list.order == events)
        #expect(Set(list.blocks.map(\.frame.height)).count == 1, "however long each is")
        let names = list.subviews.compactMap { $0 as? NSTextField }.sorted { $0.frame.minY < $1.frame.minY }
        #expect(names.count == 3)
        for (index, name) in names.enumerated() {
            let first = list.blocks[index * 2].frame
            let cell = try #require(name.cell)
            #expect(name.frame.width >= cell.cellSize.width, "it isn't cut short")
            #expect(name.frame.maxY <= first.minY + 1 && first.minY - name.frame.maxY < Spacing.small, "over its day's first event")
        }
    }

    @Test func aLongListOfEventsScrollsAndFollowsTheArrows() async throws {
        _ = try showNextWeek(count: 20)
        let calendar = try #require(calendar)
        let (list, scroll) = (calendar.list, calendar.scrollView)
        let top = { scroll.contentView.bounds.minY }
        await expect("the first events have blocks") { !list.blocks.isEmpty }
        #expect(list.order == events)
        #expect(list.blocks.count < events.count, "those far out of sight have none")
        #expect(list.frame.height == list.leastHeight && list.frame.height > scroll.contentSize.height)
        window?.makeFirstResponder(list)
        list.doCommand(by: #selector(NSResponder.moveUp(_:)))
        #expect(model.selection == [events[59].selectionID], "the last, with none selected")
        await expect("the last is in sight, and selected") {
            list.blocks.contains { $0.event == self.events[59] && $0.isSelected && list.visibleRect.contains($0.frame) }
        }
        #expect(top() > 0, "the calendar has scrolled")
        model.pickToday()
        await expect("another day starts at the top") { list.isHidden && top() <= 0 }
        #expect(calendar.day.frame.height == scroll.contentSize.height, "a day doesn't scroll")
        model.pick(nextWeek)
        await expect("the list is back at its top") { !list.isHidden && top() <= 0 }
    }

    // MARK: The month

    private enum Mouse { case down, dragged }

    /// Clicks the month's cell for `day`, or drags to it.
    private func mouse(_ mouse: Mouse = .down, on day: LocalDate, count: Int = 1, _ flags: NSEvent.ModifierFlags = []) throws {
        let grid = try #require(calendar).grid
        grid.layoutSubtreeIfNeeded()
        let cell = try #require(grid.cells.first { $0.day?.day == day })
        let event = try #require(
            NSEvent.mouseEvent(
                with: mouse == .down ? .leftMouseDown : .leftMouseDragged,
                location: grid.convert(NSPoint(x: cell.frame.midX, y: cell.frame.midY), to: nil), modifierFlags: flags, timestamp: 0,
                windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
        if mouse == .down { grid.mouseDown(with: event) } else { grid.mouseDragged(with: event) }
    }

    private func press(_ key: NSEvent.SpecialKey, _ flags: NSEvent.ModifierFlags = []) throws {
        let grid = try #require(calendar).grid
        let characters = String(key.unicodeScalar)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
        grid.keyDown(with: event)
    }

    /// March 2027 in the calendar, with the 10th picked, and each day of it by its number.
    private func showMarch() throws -> (Int) -> LocalDate {
        _ = try show()
        let day = { LocalDate(2027, 3, $0) }
        model.pick(DayRun(day(10)))
        try #require(calendar).grid.show(
            MonthLayout(day(1), events: [], weekStart: Calendar.current.firstWeekday), filledWords: "", picked: DayRun(day(10)), today: model.today)
        return day
    }

    @Test func theMousePicksDaysInTheMonth() async throws {
        let march = try showMarch()
        try mouse(on: march(17))
        #expect(model.days == DayRun(march(17)))
        try mouse(.dragged, on: march(12))
        #expect(model.days == DayRun(from: march(12), to: march(17)), "a drag picks a run, back as well as on")
        try mouse(.dragged, on: march(19))
        #expect(model.days == DayRun(from: march(17), to: march(19)))
        try mouse(on: march(22), .shift)
        #expect(model.days == DayRun(from: march(17), to: march(22)), "and so does a Shift-click")
        try mouse(on: march(9), count: 2)
        #expect(model.days == AppModel.week(of: march(9)))
        let grid = try #require(calendar).grid
        #expect(window?.firstResponder === grid)
        grid.name.performClick(nil)
        #expect(model.days == .month(of: march(1)))
        await expect("the ends have circles, and the days between are picked") {
            grid.cells.filter(\.isEnd).map { $0.day?.day } == [march(1), march(31)] && grid.cells.count(where: \.isPicked) == 31
        }
    }

    @Test func theKeyboardPicksDaysInTheMonth() throws {
        let march = try showMarch()
        try press(.rightArrow)
        #expect(model.days == DayRun(march(11)))
        try press(.downArrow)
        #expect(model.days == DayRun(march(18)))
        try press(.leftArrow, .shift)
        try press(.upArrow, .shift)
        #expect(model.days == DayRun(from: march(10), to: march(18)))
        try press(.rightArrow, .shift)
        #expect(model.days == DayRun(from: march(11), to: march(18)), "the end that moved goes on moving")
        try press(.rightArrow)
        #expect(model.days == DayRun(march(19)), "past the run's end")
    }

    @Test func onlyGoingOutOfSightChangesTheMonth() async throws {
        let march = try showMarch()
        let grid = try #require(calendar).grid
        let grey = try #require(grid.cells.last?.day?.day)
        #expect(grey > march(31))
        try mouse(on: grey)
        #expect(model.days == DayRun(grey) && model.month == march(1), "a day of the next month is picked where it is")
        model.stepDays(by: 1)
        #expect(model.month == .init(2027, 4, 1), "until it's no longer in sight")
        grid.next.performClick(nil)
        #expect(model.month == .init(2027, 5, 1) && model.days == DayRun(grey.adding(days: 1)), "the buttons leave what's picked")
        await expect("the calendar asks for that month's events") {
            self.asked.first == MonthLayout.run(LocalDate(2027, 5, 1), weekStart: Calendar.current.firstWeekday)
        }
        #expect(!model.isOnToday)
        model.pickToday()
        #expect(model.isOnToday && model.days == DayRun(model.today))
    }

    @Test func theJournalGoesToTheNearestDaysWithSomethingInThem() throws {
        let written = model.today.adding(days: -5)
        let entry = Journal.write("A short day.", about: nil, in: model.context, boundary: DayBoundary(minutes: 0), calendar: .current)
        entry.localDay = written
        model.save()
        model.go(to: .journal)
        #expect(model.days == DayRun(model.today) && !model.canStepDays(by: 1), "nothing's been written after today")
        model.stepDays(by: -1)
        #expect(model.days == DayRun(written) && !model.canStepDays(by: -1))
        model.stepDays(by: 1)
        #expect(model.days == DayRun(model.today))
        model.pick(DayRun(model.today.adding(days: 5)))
        model.stepDays(by: -1)
        #expect(model.days == DayRun(model.today), "back from a day to come is today")
        let week = AppModel.week(of: model.today)
        model.pick(week)
        model.stepDays(by: -1)
        #expect(model.days == week.stepped(by: -1), "several days go to as many before them")
    }

    @Test func todayClearsTheJournalsFilter() {
        model.go(to: .journal)
        model.listWords[.journal] = "fence"
        #expect(model.canPickToday)
        model.pickToday()
        #expect(model.listWords[.journal] == nil && !model.canPickToday)
    }

    @Test func theJournalHasTheDaysPicked() async throws {
        let days = DayRun(from: model.today.adding(days: -4), to: model.today)
        for (day, text) in [(days.first, "First"), (days.last, "Second"), (days.first.adding(days: -1), "Before them")] {
            Journal.write(text, about: nil, in: model.context, boundary: DayBoundary(minutes: 0), calendar: .current).localDay = day
        }
        model.save()
        let feed = JournalFeed()
        feed.show(.days(days), model: model)
        #expect(feed.rows.filter { !$0.isSelectable }.map(\.content) == [.day(days.first), .day(days.last)], "each under its name")
        #expect(feed.rows.count == 4 && !feed.isEmpty)
        feed.show(.days(DayRun(days.first)), model: model)
        #expect(feed.rows.count == 1 && feed.rows.allSatisfy(\.isSelectable), "a single day's name is the window's subtitle")
        feed.show(.days(DayRun(model.today.adding(days: 1))), model: model)
        #expect(feed.isEmpty)
    }

    // MARK: The page's dots, and drops

    /// The days in the month with the page's dot, once they're `days`.
    private func expectFilled(_ days: Set<LocalDate>, _ comment: Comment) async throws {
        let grid = try #require(calendar).grid
        await expect(comment) { Set(grid.cells.compactMap(\.day).filter(\.isFilled).map(\.day)) == days }
    }

    @Test func daysWithSomethingToDoHaveTheirOwnDot() async throws {
        _ = try showTomorrow()
        try await expectFilled([tomorrow], "tomorrow has something to start")
        let item = Item(title: "Return the ladder", bucket: .action)
        model.context.insert(item)
        item.setDay(model.today, for: .due)
        model.save()
        try await expectFilled([model.today, tomorrow], "a new one adds its day")
        model.go(to: .inbox)
        try await expectFilled([model.today, tomorrow], "they're the same beside every page")
    }

    @Test func besideTheJournalTheDotsAreItsEntries() async throws {
        _ = try showTomorrow()
        let entry = Journal.write("A short day.", about: nil, in: model.context, boundary: DayBoundary(minutes: 0), calendar: .current)
        entry.localDay = model.today
        model.save()
        model.go(to: .journal)
        try await expectFilled([model.today], "only the day written about")
        model.context.delete(entry)
        model.save()
        try await expectFilled([], "until what was written is gone")
        model.go(to: .agenda)
        try await expectFilled([tomorrow], "Agenda has its own")
    }

    /// Drags `item` over `day` in the month and lets go. Gives whether the day would take it, and
    /// whether it did.
    private func drag(_ item: Item, to day: LocalDate) throws -> (takes: Bool, took: Bool) {
        let grid = try #require(calendar).grid
        let cell = try #require(grid.cells.first { $0.day?.day == day })
        let drag = Drag(
            try JSONEncoder().encode(ItemsDrag(ids: [item.id])), at: grid.convert(NSPoint(x: cell.frame.midX, y: cell.frame.midY), to: nil))
        let takes = grid.draggingEntered(drag) == .move
        #expect(cell.isTargeted == takes)
        let took = grid.performDragOperation(drag)
        #expect(!cell.isTargeted)
        return (takes, took)
    }

    @Test func whatsDroppedOnADayStartsOnIt() async throws {
        _ = try show()
        let item = Item(title: "Call the dentist", bucket: .action)
        model.context.insert(item)
        model.save()
        await expect("the month is on screen") { self.calendar?.grid.cells.first?.day != nil }
        #expect(try drag(item, to: tomorrow) == (true, true))
        #expect(item.day(.scheduled) == tomorrow)
        #expect(model.days == DayRun(model.today), "what's picked stays")
        let yesterday = model.today.adding(days: -1)
        model.showMonth(of: yesterday)
        await expect("yesterday is in sight") { self.calendar?.grid.cells.contains { $0.day?.day == yesterday } == true }
        #expect(try drag(item, to: yesterday) == (false, false), "a day before today takes none")
        #expect(item.day(.scheduled) == tomorrow)
        model.pickToday()
        await expect("today is in sight") { self.calendar?.grid.cells.contains { $0.day?.day == self.model.today } == true }
        #expect(try drag(item, to: model.today) == (true, true))
        #expect(item.day(.scheduled) == model.today)
    }

    @Test(arguments: [Bucket.inbox, .waiting, .someday, .reference])
    func whatsDroppedOnADayFromAnotherListIsATaskForIt(from list: Bucket) async throws {
        _ = try show()
        let item = Item(title: "Call the dentist", bucket: list)
        model.context.insert(item)
        model.save()
        await expect("the month is on screen") { self.calendar?.grid.cells.first?.day != nil }
        #expect(try drag(item, to: tomorrow) == (true, true))
        #expect(item.list == .action && item.day(.scheduled) == tomorrow)
        #expect(try drag(item, to: tomorrow) == (false, false), "it's there already")
    }

    // MARK: How it's drawn

    @Test(arguments: [NSColor.systemGreen, .systemOrange, .systemYellow, .systemRed, .systemBlue, .systemBrown, .white, .black])
    func whiteWordsReadOnASelectedEvent(color: NSColor) {
        #expect(DayBlock.contrastWithWhite(of: DayBlock.selected(color)) >= 4.5)
    }

    @Test func severalDaysWithNoEventsSaySo() async throws {
        _ = try showNextWeek(count: 0)
        let list = try #require(calendar).list
        await expect("it says there are none") { list.subviews.compactMap { ($0 as? NSTextField)?.stringValue } == ["No events"] }
        #expect(!list.canBecomeKeyView, "Tab skips it")
    }

    @Test func anEventsMenuIsItsRows() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        let (_, blocks) = try await day(with: 2)
        let click = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        let menu = try #require(blocks[0].menu(for: click))
        let row = NSMenu()
        RowMenuItem.fill(row, with: RowMenuItem.event(events[0], model: model))
        #expect(menu.items.map(\.title) == row.items.map(\.title))
        #expect(model.selection.isEmpty)
    }

    @Test func everyEventHasItsOwnBlock() async throws {
        let table = try showTomorrow()
        await expect(["heading", "item"], in: table)
        let allDay = (1...4).map { number in
            CalendarEvent(
                id: "Trip \(number)", title: "Trip \(number)", start: tomorrow.date(in: .current), end: tomorrow.adding(days: 1).date(in: .current),
                isAllDay: true, calendarID: "home", reach: .always, in: .current)
        }
        events = allDay + (1...5).map { Self.event("Call \($0)", on: tomorrow, hour: 10) }
        model.pickToday()
        model.pick(DayRun(tomorrow))
        let (_, blocks) = try await day(with: 9)
        #expect(blocks.map(\.event) == events)
        #expect(Set(blocks.prefix(4).map(\.frame.minY)).count == 4, "the all-day ones are a row each")
        #expect(Set(blocks.suffix(5).map(\.frame.minX)).count == 5, "those at the same time each show an edge")
    }

    @Test func todaysHeadingSaysHowMuchIsDone() async throws {
        let items = (1...3).map { number in
            let item = Item(title: "Item \(number)", bucket: .action)
            model.context.insert(item)
            item.setDay(model.today, for: .scheduled)
            return item
        }
        model.save()
        let table = try show()
        await expect(["heading", "item", "item", "item"], in: table)
        let heading = { table.view(atColumn: 0, row: 0, makeIfNecessary: true)?.accessibilityLabel() }
        #expect(heading() == "To Do")
        model.edit([items[0]], named: "Done") { $0.markDone() }
        for _ in 0..<60 where heading() == "To Do" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(heading() == "To Do, 1 of 3 done")
    }
}

/// Rows being dragged over a view, at a place in its window.
private final class Drag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow? = nil
    let draggingSourceOperationMask: NSDragOperation = .move
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSource: Any? = nil
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(_ rows: Data, at location: NSPoint) {
        draggingLocation = location
        super.init()
        draggingPasteboard.setData(rows, forType: ItemsDrag.pasteboardType)
    }

    isolated deinit { draggingPasteboard.releaseGlobally() }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}
