import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// The day by the settings' day boundary, and when it started.
@MainActor
struct TasksDayTests {
    @Test func theDayFollowsTheSettingsBoundary() throws {
        let container = try TasksSchema.container(at: nil)
        let context = container.mainContext
        let settings = AppSettings()
        settings.dayBoundaryTime = 2 * 60
        context.insert(settings)
        try context.save()
        let day = TasksDay(context: context)
        let boundary = DayBoundary(minutes: 2 * 60)
        #expect(day.boundary == boundary)
        #expect(day.today == boundary.day(at: .now, in: .current))
        #expect(day.start == boundary.start(of: day.today, in: .current))
    }
}
