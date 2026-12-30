import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Agenda shown as its list or as the board, and Agenda's own Show Done.
@MainActor
struct AgendaBoardTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
    }

    @Test func goingToAgendaShowsTheBoardWhileItsSwitchedOn() {
        model.go(to: .inbox)
        model.agendaAsBoard = true
        model.go(to: .agenda)
        #expect(model.page == .overview)
        model.agendaAsBoard = false
        #expect(model.page == .agenda)
        model.agendaAsBoard = true
        #expect(model.page == .overview)
        model.go(to: .waiting)
        model.agendaAsBoard = false
        #expect(model.page == .waiting)
    }

    @Test func agendaKeepsItsOwnShowDone() {
        model.showsDone = true
        model.agendaShowsDone = true
        model.go(to: .agenda)
        model.showsDoneHere = false
        #expect(!model.agendaShowsDone && model.showsDone)
        #expect(model.agendaDoneSince == .distantFuture && model.doneSince != .distantFuture)
        model.go(to: .actions)
        #expect(model.showsDoneHere)
        model.showsDoneHere = false
        #expect(!model.showsDone && !model.agendaShowsDone)
    }

    @Test func theBoardShowsWhatsDoneWhateverShowDoneSays() {
        model.showsDone = false
        model.agendaAsBoard = true
        model.go(to: .agenda)
        #expect(model.showsDoneHere && model.boardDoneSince == model.day.start)
        model.agendaAsBoard = false
    }
}
