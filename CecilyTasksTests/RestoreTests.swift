import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// Restoring a backup over what's in the store: asking first, then backing up and replacing.
@MainActor
struct RestoreTests {
    let model: AppModel
    let backup: URL

    init() throws {
        model = try Store.open().get().model
        model.undoManager = UndoManager()
        backup = FileManager.default.temporaryDirectory.appending(path: "RestoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func add(_ title: String) {
        model.context.insert(Item(title: title, bucket: .action))
        model.save()
    }

    private func titles() throws -> [String] {
        try model.context.fetch(FetchDescriptor<Item>()).map(\.title).sorted()
    }

    @Test func choosingABackupAsksWithWhatEachHas() throws {
        defer { try? FileManager.default.removeItem(at: backup) }
        add("Book the boiler service")
        try FullExport.write(model.context, to: backup)
        add("Order the paint")
        model.chooseRestore(from: backup)
        let pending = try #require(model.pendingRestore)
        #expect(pending.backup.items == 1 && pending.current.items == 2)
        model.cancelRestore()
        let titles = try titles()
        #expect(model.pendingRestore == nil && titles == ["Book the boiler service", "Order the paint"])
    }

    @Test func restoringReplacesEverythingAndBacksUpWhatWasThere() throws {
        defer { try? FileManager.default.removeItem(at: backup) }
        add("Book the boiler service")
        try FullExport.write(model.context, to: backup)
        add("Order the paint")
        model.chooseRestore(from: backup)
        model.confirmRestore()
        let result = try #require(model.restored)
        defer { try? FileManager.default.removeItem(at: result.before) }
        let titles = try titles()
        #expect(result.items == 1 && titles == ["Book the boiler service"])
        let before = try FullExport.read(result.before)
        #expect(FullExport.counts(in: before).items == 2)
    }

    @Test func restoringTwiceKeepsBothBackupsOfWhatWasThere() throws {
        defer { try? FileManager.default.removeItem(at: backup) }
        add("Book the boiler service")
        try FullExport.write(model.context, to: backup)
        add("Order the paint")
        model.chooseRestore(from: backup)
        model.confirmRestore()
        let first = try #require(model.restored).before
        defer { try? FileManager.default.removeItem(at: first) }
        add("Sand the door")
        add("Fill the cracks")
        model.chooseRestore(from: backup)
        model.confirmRestore()
        let second = try #require(model.restored).before
        defer { try? FileManager.default.removeItem(at: second) }
        #expect(first != second)
        #expect(FullExport.counts(in: try FullExport.read(first)).items == 2)
        #expect(FullExport.counts(in: try FullExport.read(second)).items == 3)
    }

    @Test func aFolderThatIsntABackupIsSaidAndChangesNothing() throws {
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: backup) }
        add("Book the boiler service")
        model.chooseRestore(from: backup)
        #expect(model.pendingRestore == nil && model.exportProblem != nil)
        #expect(try titles() == ["Book the boiler service"])
    }
}
