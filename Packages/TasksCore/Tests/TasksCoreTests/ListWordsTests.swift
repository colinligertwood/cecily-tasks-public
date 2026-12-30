import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// What lists call their groups and parts, and what Agenda's stops say, where it doesn't depend on
/// the language dates are written in.
@MainActor
struct ListWordsTests {
    let context: ModelContext

    init() throws {
        context = try .inMemory()
    }

    @Test func eachGroupsHeading() {
        let calls = Context(name: "Calls")
        let home = Area(name: "Home")
        let untitled = Area(name: "")
        let task = Item(title: "Move house", bucket: .action)
        context.insert(calls)
        context.insert(home)
        context.insert(untitled)
        context.insert(task)
        let headings: [(ListGroup.Heading, String?)] = [
            (.context(calls), "Calls"), (.project(task), "Move house"), (.area(home), "Home"), (.area(untitled), "Untitled"),
            (.person("Sam"), "Sam"), (.noContext, "Anywhere"), (.noProject, "Not Under a Task"), (.noArea, "No Area"),
            (.noPerson, "For No One"), (.all, nil),
        ]
        for (heading, title) in headings {
            #expect(heading.title == title)
        }
    }

    @Test func agendasParts() {
        #expect(AgendaPart.toDo.heading == "To Do")
        #expect(AgendaPart.followUp.heading == "Follow-Ups")
    }

    @Test func calendarsHeadingAndItsButton() {
        #expect(AgendaEvents.heading == "Calendar")
        #expect(AgendaEvents.showAllTitle(of: 7, isOpenedOut: false) == "Show All 7")
        #expect(AgendaEvents.showAllTitle(of: 7, isOpenedOut: true) == "Show Less")
    }

    @Test func stopsNamedInWords() {
        let today = LocalDate(2026, 10, 26)
        let stop = { (kind: TimelineStop.Kind, days: Int) in TimelineStop(kind: kind, first: today.adding(days: days), last: nil) }
        #expect(stop(.today, 0).heading(today: today) == "Today")
        #expect(stop(.day, 1).heading(today: today) == "Tomorrow")
        #expect(stop(.thisWeek, 0).heading(today: today) == "This Week")
        #expect(stop(.nextWeek, 7).heading(today: today) == "Next Week")
        #expect(stop(.later, 400).heading(today: today) == "Later")
    }
}
