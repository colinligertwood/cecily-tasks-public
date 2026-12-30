import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
struct HistoryRecordingTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try TasksSchema.container(at: nil)
        context = ModelContext(container)
        try TasksSchema.seed(context)
    }

    func records() throws -> [ItemDay] {
        try ModelContext(container).fetch(FetchDescriptor<ItemDay>())
    }

    func saves() throws -> Int {
        try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).count
    }

    /// Waits until something's been recorded, for up to five seconds.
    func recordsOnceMade() async throws -> [ItemDay] {
        let end = ContinuousClock.now + .seconds(5)
        while try records().isEmpty, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
        }
        return try records()
    }

    func save(_ title: String) throws {
        context.insert(Item(title: title, list: .action))
        try context.save()
    }

    @Test func aSaveIsRecordedAMomentAfter() async throws {
        let recording = HistoryRecording(container: container, delay: .milliseconds(20))
        try save("Call the dentist")
        #expect(try records().isEmpty)
        #expect(try await recordsOnceMade().map(\.title) == ["Call the dentist"])
        withExtendedLifetime(recording) {}
    }

    @Test func recordingNowDoesntWait() throws {
        let recording = HistoryRecording(container: container, delay: .seconds(60))
        try save("Call the dentist")
        recording.recordNow()
        #expect(try records().map(\.title) == ["Call the dentist"])
    }

    @Test func itsOwnSavesDontSetItRecordingAgain() async throws {
        let recording = HistoryRecording(container: container, delay: .milliseconds(20))
        try save("Call the dentist")
        _ = try await recordsOnceMade()
        let after = try saves()
        try await Task.sleep(for: .milliseconds(400))
        #expect(try saves() == after)
        withExtendedLifetime(recording) {}
    }
}
