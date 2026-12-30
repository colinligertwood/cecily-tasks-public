import Foundation
import SwiftData
import Testing

@testable import TasksCore

@MainActor
final class ExportTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    static let now = LocalDate(2026, 10, 21).date(in: calendar, hour: 10, minute: 30)

    let context: ModelContext
    let folder: URL

    init() throws {
        context = try .inMemory(seeded: true)
        try Self.fill(context)
        folder = FileManager.default.temporaryDirectory.appending(path: "ExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Writes a full export of `store`, or of the filled store, to `folder`.
    func export(_ store: ModelContext? = nil) throws {
        try FullExport.write(store ?? context, to: folder, now: Self.now, calendar: Self.calendar)
    }

    /// A record of every type: an area with a task, its subtask and a repeating action, a note
    /// with an attachment, a context of its own, a finished review, an item to raise at the note,
    /// and a day's changes to the task.
    static func fill(_ context: ModelContext) throws {
        let home = Area(name: "Home")
        let garden = Context(name: "Garden", symbol: "leaf")
        let fence = Item(title: "Fence painted", list: .action)
        fence.area = home
        fence.body = "Green, *two* coats."
        fence.dueDate = LocalDate(2026, 11, 2).storedDate
        let sand = Item(title: "Sand the fence", list: .action)
        sand.parent = fence
        sand.contexts = [garden]
        let bins = Item(title: "Put the bins out", list: .action)
        let repetition = Repetition()
        repetition.rule = RepeatRule(.schedule(Recurrence(.weekly, byDay: [.init(.tuesday)])))
        bins.repeatRule = repetition
        let note = Item(title: "Paint colours", list: .reference)
        let swatch = Attachment(filename: "swatch.png", contentType: "public.png", data: TestFiles.image(width: 40, height: 30))
        swatch.item = note
        let review = ReviewRecord()
        review.startedAt = now.addingTimeInterval(-86400)
        review.completedAt = review.startedAt.addingTimeInterval(1800)
        review.stepsDone = ReviewList.allCases.map(\.rawValue)
        let painted = ItemDay()
        painted.itemID = fence.id
        painted.localDay = LocalDate(2026, 10, 20)
        painted.device = "Mac"
        painted.firstChangeAt = now.addingTimeInterval(-90000)
        painted.lastChangeAt = now.addingTimeInterval(-86400)
        painted.changes = [.notes, .due]
        painted.title = fence.title
        painted.list = .action
        painted.areaName = home.name
        painted.taskTitle = "Garden"
        painted.meetings = ["Paint colours"]
        painted.notes = "Green, one coat."
        let update = JournalEntry()
        update.itemID = fence.id
        update.itemTitle = fence.title
        update.taskID = UUID()
        update.at = now.addingTimeInterval(-86400)
        update.localDay = LocalDate(2026, 10, 20)
        update.device = "Mac"
        update.text = "First coat on. *Two* more days."
        let logged = JournalEntry()
        logged.kind = .logged
        logged.itemID = fence.id
        logged.itemTitle = fence.title
        logged.at = now.addingTimeInterval(-86000)
        logged.localDay = LocalDate(2026, 10, 20)
        logged.device = "Mac"
        logged.changes = [.due]
        logged.values = [.due: JournalValue(day: LocalDate(2026, 11, 2))]
        for model in [home, garden, fence, sand, bins, repetition, note, swatch, review, painted, update, logged] as [any PersistentModel] {
            context.insert(model)
        }
        note.calendarEventID = "paint-meeting"
        _ = Raisings.add([bins], at: note, in: context)
        try context.save()
    }

    func emptyStore() throws -> ModelContext {
        let empty = try ModelContext.inMemory(seeded: true)
        try empty.save()
        return empty
    }

    /// Every synced record in `context`, by type and record name, with its synced values.
    func records(_ context: ModelContext) throws -> [String: [String: SyncValue]] {
        var all: [String: [String: SyncValue]] = [:]
        for type in SyncModels.all { try collect(type, context, into: &all) }
        return all
    }

    private func collect<T: SyncModel>(_ type: T.Type, _ context: ModelContext, into all: inout [String: [String: SyncValue]]) throws {
        for object in try context.fetch(FetchDescriptor<T>()) {
            all["\(T.recordType)/\(object.recordName)"] = object.syncFields()
        }
    }

    @Test func aFullExportRestoresWithNothingLost() throws {
        try export()
        let restored = try emptyStore()
        try FullExport.restore(from: folder, into: restored)

        let before = try records(context)
        let after = try records(restored)
        #expect(after.keys.sorted() == before.keys.sorted())
        for (key, fields) in before {
            #expect(after[key] == fields, "\(key)")
        }
        #expect(try restored.fetchCount(FetchDescriptor<Item>()) == context.fetchCount(FetchDescriptor<Item>()))
        let attachments = try restored.fetch(FetchDescriptor<TasksCore.Attachment>())
        #expect(!attachments.isEmpty)
        #expect(attachments.allSatisfy { $0.data != nil && $0.item != nil })
        #expect(try restored.fetch(FetchDescriptor<Repetition>()).allSatisfy { $0.item != nil })
    }

    @Test func everySyncedFieldIsExported() throws {
        try export()
        let contents = try FullExport.read(folder)
        #expect(contents.version == FullExport.formatVersion)
        for record in contents.records {
            let names = SyncModels.fieldNames[record.type] ?? []
            let assets = SyncModels.assets[record.type] ?? []
            #expect(Set(record.fields.keys) == Set(names).subtracting(assets), "\(record.type)")
            #expect(Set(record.files.keys).isSubset(of: assets))
        }
        #expect(Set(contents.records.map(\.type)) == Set(SyncModels.all.map { $0.recordType }))
    }

    @Test func attachmentsAreFilesByTheirNames() throws {
        try export()
        for attachment in try context.fetch(FetchDescriptor<TasksCore.Attachment>()) {
            let url = folder.appending(path: "Attachments/\(attachment.recordName)/\(FullExport.safeFilename(attachment.filename))")
            #expect(try Data(contentsOf: url) == attachment.data)
        }
    }

    /// A store with one item, which has an attachment named `filename`, holding `data` and a
    /// thumbnail of its own.
    func storeWithAttachment(named filename: String, data: Data) throws -> ModelContext {
        let store = try emptyStore()
        let item = Item(title: "Boiler", list: .reference)
        store.insert(item)
        let attachment = TasksCore.Attachment(filename: filename, contentType: "com.adobe.pdf", data: data)
        attachment.thumbnail = Data("thumbnail picture".utf8)
        store.insert(attachment)
        attachment.item = item
        try store.save()
        return store
    }

    @Test(arguments: ["thumbnail", "Thumbnail", String(repeating: "Boiler service ", count: 30) + "receipt.pdf"])
    func anAttachmentWhateverItsNameIsBackedUpWithItsThumbnail(_ filename: String) throws {
        let data = Data("the receipt".utf8)
        try export(try storeWithAttachment(named: filename, data: data))
        let restored = try emptyStore()
        try FullExport.restore(from: folder, into: restored)
        let attachment = try #require(try restored.fetch(FetchDescriptor<TasksCore.Attachment>()).first)
        #expect(attachment.data == data && attachment.thumbnail == Data("thumbnail picture".utf8) && attachment.filename == filename)
    }

    @Test func aLongFilenameIsShortenedBeforeItsExtension() {
        let name = FullExport.safeFilename(String(repeating: "é", count: 200) + ".pdf")
        #expect(name.utf8.count <= FullExport.longestFilename && name.hasSuffix("é.pdf"))
        #expect(FullExport.safeFilename("Boiler manual.pdf") == "Boiler manual.pdf")
    }

    @Test func listsAndAreasAreMarkdownFiles() throws {
        try export()
        for name in ["Inbox", "Tasks", "Waiting", "Someday", "Notes"] {
            let text = try String(contentsOf: folder.appending(path: "\(name).md"), encoding: .utf8)
            #expect(text.hasPrefix("# \(name)\n"))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "Trash.md").path))
        for area in try context.fetch(FetchDescriptor<Area>()) {
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Areas/\(MarkdownExport.filename(for: area.name))").path))
        }
    }

    @Test func restoringReplacesWhatsInTheStore() throws {
        try export()
        let before = try records(context)
        let fence = try #require(try context.fetch(FetchDescriptor<Item>()).first { $0.title == "Fence painted" })
        fence.title = "Fence stained"
        fence.body = ""
        fence.area = nil
        fence.dueDate = nil
        let review = try #require(try context.fetch(FetchDescriptor<ReviewRecord>()).first)
        review.stepsDone = ["extra"]
        let work = Area(name: "Work")
        let calls = Context(name: "Calls", symbol: "phone")
        let extra = Item(title: "Made after the backup", list: .inbox)
        extra.area = work
        extra.contexts = [calls]
        for model in [work, calls, extra] as [any PersistentModel] { context.insert(model) }
        try context.delete(model: TasksCore.Attachment.self)
        try context.save()

        try FullExport.restore(from: folder, into: context)

        let after = try records(context)
        #expect(after.keys.sorted() == before.keys.sorted())
        for (key, fields) in before {
            #expect(after[key] == fields, "\(key)")
        }
        #expect(try context.fetch(FetchDescriptor<TasksCore.Attachment>()).allSatisfy { $0.data != nil && $0.item != nil })
    }

    @Test func restoringKeepsTheBuiltInContextsAndSettings() throws {
        let empty = try emptyStore()
        try export(empty)
        let builtIn = try context.fetch(FetchDescriptor<Context>()).filter(\.isBuiltIn).map(\.id).sorted()
        try FullExport.restore(from: folder, into: context)
        #expect(try context.fetchCount(FetchDescriptor<Item>()) == 0 && context.fetchCount(FetchDescriptor<Area>()) == 0)
        #expect(try context.fetch(FetchDescriptor<Context>()).map(\.id).sorted() == builtIn)
        #expect(try context.fetchCount(FetchDescriptor<AppSettings>()) == 1)
    }

    @Test func aBackupMissingAFileChangesNothing() throws {
        try export()
        try FileManager.default.removeItem(at: folder.appending(path: FullExport.attachmentsFolder))
        context.insert(Item(title: "Made after the backup", list: .inbox))
        try context.save()
        let before = try records(context)
        #expect(throws: FullExport.Failure.self) { try FullExport.restore(from: folder, into: context) }
        #expect(try records(context) == before)
    }

    @Test func aStoreAndABackupAreCountedAlike() throws {
        try export()
        let counts = try FullExport.counts(in: context)
        #expect(counts == FullExport.Counts(items: 4, areas: 1, contexts: 1))
        #expect(FullExport.counts(in: try FullExport.read(folder)) == counts)
        #expect(counts.description == "4 items, 1 area, and 1 context")
    }

    @Test func aFolderThatIsntAnExportIsRefused() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(throws: FullExport.Failure.notAnExport) { try FullExport.restore(from: folder, into: try emptyStore()) }
    }

    @Test func anItemAsMarkdown() throws {
        let area = Area(name: "Home")
        let item = Item(title: "Paint the fence", list: .action)
        item.area = area
        item.dueDate = LocalDate(2026, 11, 2).storedDate
        item.body = "Buy *green* paint."
        context.insert(area)
        context.insert(item)
        for (index, title) in ["Sand it", "First coat"].enumerated() {
            let child = Item(title: title, list: .action)
            child.sortOrder = Double(index)
            child.parent = item
            context.insert(child)
        }
        item.children?.first { $0.title == "Sand it" }?.markDone(at: Self.now)

        #expect(
            MarkdownExport.markdown(for: item, calendar: Self.calendar) == """
                # Paint the fence

                - Area: Home
                - Due: 2026-11-02

                - [x] Sand it
                - [ ] First coat

                Buy *green* paint.
                """)
        #expect(MarkdownExport.openSubtasks(of: item) == "- [ ] First coat")
    }

    @Test(arguments: [("Plans/2027", "Plans-2027.md"), ("", "Untitled.md"), (".hidden", "file.hidden.md"), ("Home", "Home.md")])
    func fileNames(_ title: String, _ expected: String) {
        #expect(MarkdownExport.filename(for: title) == expected)
    }
}
