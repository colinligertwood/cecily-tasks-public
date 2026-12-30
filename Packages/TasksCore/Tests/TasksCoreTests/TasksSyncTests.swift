import Foundation
import SwiftData
import Testing

@testable import TasksCore

/// One device: a store on disk (change history needs one), sync, and an engine talking to a
/// shared `MemoryServer` in place of iCloud.
@MainActor
final class SyncedDevice {
    let folder: URL
    var container: ModelContainer
    let server: MemoryServer
    var engine: MemorySyncEngine
    var sync: TasksSync
    var engineState: Data?
    var lostEdits: [String] = []

    init(_ server: MemoryServer, before: ((ModelContext) throws -> Void)? = nil) throws {
        self.server = server
        folder = FileManager.default.temporaryDirectory.appending(path: "TasksSyncTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try TasksSchema.container(at: folder.appending(path: "Tasks.store"))
        let context = ModelContext(container)
        try TasksSchema.seed(context)
        if let before {
            try before(context)
            try context.save()
        }
        try TasksSync.begin(container: container)
        engine = MemorySyncEngine(server: server)
        sync = try TasksSync(container: container, engine: engine)
        attach()
        sync.recordEverything()
        sync.resume()
    }

    private func attach() {
        engine.attach(sync, zone: TasksSync.zoneName)
        engine.stateDidChange = { [weak self] in self?.engineState = $0 }
        sync.editsLost = { [weak self] in self?.lostEdits += $0 }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Makes a change and saves it, as the app would.
    func edit(_ change: (ModelContext) throws -> Void) throws {
        let context = ModelContext(container)
        try change(context)
        try context.save()
        sync.captureLocalChanges()
    }

    func all<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        try ModelContext(container).fetch(FetchDescriptor<T>())
    }

    func item(_ title: String) throws -> Item? {
        try all(Item.self).first { $0.title == title }
    }

    func sync() async throws {
        try await engine.sendChanges()
        try await engine.fetchChanges()
    }

    /// Quits and relaunches: the store, its sync state and the engine's state come back.
    func relaunch() throws {
        container = try TasksSchema.container(at: folder.appending(path: "Tasks.store"))
        engine = MemorySyncEngine(server: server, state: engineState)
        sync = try TasksSync(container: container, engine: engine)
        attach()
        sync.resume()
    }
}

@MainActor
struct TasksSyncTests {
    let server: MemoryServer
    let zone = TasksSync.zoneName

    init() {
        server = MemoryServer()
        server.createZone(TasksSync.zoneName)
    }

    private func settle(_ devices: [SyncedDevice]) async throws {
        for _ in 0..<3 { for device in devices { try await device.sync() } }
    }

    @Test func aSubtaskItsTaskContextRepeatAndAttachmentReachTheOtherDevice() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        let file = Data((0..<5000).map { UInt8($0 % 251) })
        let rent = RepeatRule(.schedule(try Recurrence(rrule: "FREQ=MONTHLY;BYMONTHDAY=1")), showDaysBefore: 3)
        try mac.edit { context in
            let project = context.insertProject("Kitchen refitted")
            project.body = "A **finished** kitchen"
            let item = Item(title: "Email Sam for the quote", list: .action)
            item.body = "- [ ] ask about worktops"
            item.dueDate = LocalDate(2026, 11, 6).storedDate
            let attachment = TasksCore.Attachment(filename: "plan.pdf", contentType: "com.adobe.pdf", data: file)
            let repetition = Repetition()
            repetition.rule = rent
            context.insert(item)
            context.insert(attachment)
            context.insert(repetition)
            item.parent = project
            item.contexts = [try context.context(named: "Calls")]
            item.repeatRule = repetition
            attachment.item = item
        }
        try await settle([mac, phone])

        let item = try #require(try phone.item("Email Sam for the quote"))
        #expect(item.bucket == .action && item.body == "- [ ] ask about worktops")
        #expect(item.dueDate.map(LocalDate.init(day:)) == LocalDate(2026, 11, 6))
        #expect(item.project?.title == "Kitchen refitted" && item.project?.body == "A **finished** kitchen")
        #expect(item.attachments?.first?.filename == "plan.pdf" && item.attachments?.first?.data == file)
        #expect(item.attachments?.first?.byteSize == 5000)
        #expect(item.contexts?.map(\.name) == ["Calls"] && item.repeatRule?.rule == rent)
        #expect(!mac.sync.hasPendingChanges && !phone.sync.hasPendingChanges)
    }

    @Test func editsMadeOfflineOnBothDevicesAreBothKept() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { $0.insert(Item(title: "Book the van")) }
        try await settle([mac, phone])

        mac.engine.isOffline = true
        phone.engine.isOffline = true
        try mac.edit { context in try #require(try context.fetch(FetchDescriptor<Item>()).first).bucket = .action }
        try phone.edit { context in
            try #require(try context.fetch(FetchDescriptor<Item>()).first).waitingOn = "Sam"
            context.insert(Item(title: "Added offline"))
        }
        await #expect(throws: MemoryServer.Failure.offline) { try await mac.sync() }
        mac.engine.isOffline = false
        phone.engine.isOffline = false
        try await settle([mac, phone])

        for device in [mac, phone] {
            let van = try #require(try device.item("Book the van"))
            #expect(van.bucket == .action && van.waitingOn == "Sam")
            #expect(try device.item("Added offline") != nil)
        }
    }

    @Test func aReviewIsResumedOnTheOtherDeviceAndListsTickedOnBothOfflineAreAllKept() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { context in
            WeeklyReview.tick(.agenda, in: context)
            WeeklyReview.tick(.inbox, in: context)
        }
        try await settle([mac, phone])
        let resumed = try phone.all(ReviewRecord.self)
        #expect(WeeklyReview.current(resumed) != nil)
        #expect(WeeklyReview.ticked(resumed) == [.agenda, .inbox])
        #expect(WeeklyReview.next(resumed) == .waiting, "at the same list")

        mac.engine.isOffline = true
        phone.engine.isOffline = true
        try mac.edit { WeeklyReview.tick(.actions, in: $0) }
        try phone.edit { context in
            WeeklyReview.tick(.waiting, in: context)
            WeeklyReview.tick(.someday, in: context)
        }
        mac.engine.isOffline = false
        phone.engine.isOffline = false
        try await settle([mac, phone])

        for device in [mac, phone] {
            let records = try device.all(ReviewRecord.self)
            #expect(records.count == 1)
            #expect(WeeklyReview.ticked(records) == Set(ReviewList.allCases))
        }
        #expect(!mac.sync.hasPendingChanges && !phone.sync.hasPendingChanges)
    }

    @Test func reviewsStartedOnBothDevicesOfflineBecomeOne() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        mac.engine.isOffline = true
        phone.engine.isOffline = true
        try mac.edit { WeeklyReview.tick(.agenda, in: $0, at: Date(timeIntervalSinceNow: -60)) }
        try phone.edit { WeeklyReview.tick(.actions, in: $0) }
        mac.engine.isOffline = false
        phone.engine.isOffline = false
        try await settle([mac, phone])

        #expect(WeeklyReview.ticked(try phone.all(ReviewRecord.self)) == [.agenda, .actions])
        try phone.edit { WeeklyReview.finish(in: $0) }
        try await settle([mac, phone])

        for device in [mac, phone] {
            let records = try device.all(ReviewRecord.self)
            #expect(records.count == 1)
            #expect(WeeklyReview.current(records) == nil)
            #expect(Set(records.first?.stepsDone ?? []) == ["agenda", "actions"])
        }
    }

    /// A note linked to an event and an action, on both devices.
    private func meetingAndAction(_ mac: SyncedDevice, _ phone: SyncedDevice) async throws {
        try mac.edit { context in
            let note = Item(title: "Stand-up", bucket: .reference)
            note.calendarEventID = "series"
            context.insert(note)
            context.insert(Item(title: "Invoice", bucket: .action))
            context.insert(Item(title: "Rota", bucket: .action))
        }
        try await settle([mac, phone])
    }

    private func raise(_ title: String, on device: SyncedDevice, tick: Bool = false) throws {
        try device.edit { context in
            let items = try context.fetch(FetchDescriptor<Item>())
            let note = try #require(items.first { $0.title == "Stand-up" })
            let item = try #require(items.first { $0.title == title })
            _ = Raisings.add([item], at: note, in: context)
            if tick { _ = Raisings.toggleRaised(item, at: note, in: context) }
        }
    }

    @Test func raisingsMadeOfflineOnBothDevicesAreAllKept() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await meetingAndAction(mac, phone)
        try raise("Invoice", on: mac)
        try raise("Rota", on: phone)
        try await settle([mac, phone])
        for device in [mac, phone] {
            let raisings = try device.all(Raising.self)
            #expect(Set(raisings.compactMap(\.item?.title)) == ["Invoice", "Rota"])
            #expect(raisings.allSatisfy { $0.meeting?.title == "Stand-up" })
        }
    }

    @Test func theSameItemRaisedOnBothDevicesIsOneRecordAndATickSurvives() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await meetingAndAction(mac, phone)
        try raise("Invoice", on: mac, tick: true)
        try raise("Invoice", on: phone)
        try await mac.sync()
        try await phone.sync()
        try await settle([mac, phone])
        for device in [mac, phone] { #expect(try device.all(Raising.self).count == 1) }
        #expect(try mac.all(Raising.self).first?.item?.title == "Invoice")
    }

    @Test func aMeetingTakenOffAndAddedAgainComesBackOnTheOtherDevice() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await meetingAndAction(mac, phone)
        try raise("Invoice", on: mac)
        try await settle([mac, phone])
        #expect(try phone.all(Raising.self).count == 1)
        try mac.edit { context in
            let items = try context.fetch(FetchDescriptor<Item>())
            let note = try #require(items.first { $0.title == "Stand-up" })
            let item = try #require(items.first { $0.title == "Invoice" })
            _ = Raisings.takeOff([item], from: note, in: context)
        }
        try await settle([mac, phone])
        #expect(try phone.all(Raising.self).isEmpty)
        try raise("Invoice", on: mac)
        try await settle([mac, phone])
        #expect(try phone.all(Raising.self).compactMap(\.item?.title) == ["Invoice"])
    }

    @Test func aNoteChangedOnBothDevicesKeepsTheOtherVersionAsACopy() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { context in
            let item = Item(title: "Plan the party")
            item.body = "Guests: 10"
            context.insert(item)
        }
        try await settle([mac, phone])

        mac.engine.isOffline = true
        phone.engine.isOffline = true
        try mac.edit { context in try #require(try context.fetch(FetchDescriptor<Item>()).first).body = "Guests: 12, from the Mac" }
        try phone.edit { context in try #require(try context.fetch(FetchDescriptor<Item>()).first).body = "Guests: 15, from the phone" }
        mac.engine.isOffline = false
        phone.engine.isOffline = false
        // The Mac's change reaches iCloud first; the phone's reaches it last, so it's the one kept.
        try await mac.sync()
        try await settle([phone, mac])

        #expect(try mac.item("Plan the party")?.body == "Guests: 15, from the phone")
        #expect(try phone.item("Plan the party")?.body == "Guests: 15, from the phone")
        let copies = try phone.all(ConflictedCopy.self)
        #expect(copies.map(\.text) == ["Guests: 12, from the Mac"])
        #expect(copies.first?.field == "body" && copies.first?.recordType == "Item")
        #expect(try mac.all(ConflictedCopy.self).isEmpty)
    }

    @Test func aDeleteAndAnEmptiedTrashReachTheOtherDeviceWithWhatWentWithThem() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { context in
            let item = Item(title: "Scan the receipts")
            let attachment = TasksCore.Attachment(filename: "receipt.jpg", contentType: "public.jpeg", data: Data([9, 9, 9]))
            context.insert(item)
            context.insert(attachment)
            attachment.item = item
            let fence = context.insertProject("Repaint the fence")
            let paint = Item(title: "Buy fence paint", list: .action)
            context.insert(paint)
            paint.parent = fence
            context.insert(Item(title: "Book the boiler service", list: .action))
            Clarifier.file(fence, ClarifyOutcome(.trash), today: LocalDate(2026, 10, 26))
        }
        try await settle([mac, phone])
        #expect(try phone.all(TasksCore.Attachment.self).count == 1)
        let trashed = try #require(try phone.item("Repaint the fence"))
        #expect(trashed.isTrashed && trashed.bucket == .action)

        try phone.edit { context in
            for item in try context.fetch(FetchDescriptor<Item>()) where item.title == "Scan the receipts" { context.delete(item) }
        }
        try mac.edit { context in TrashList.empty(in: context) }
        try await settle([phone, mac])
        for device in [mac, phone] {
            #expect(try device.all(Item.self).map(\.title) == ["Book the boiler service"])
            #expect(try device.all(TasksCore.Attachment.self).isEmpty)
        }
        #expect(server.records(zone: zone).keys.filter { $0.type == "Item" || $0.type == "Attachment" }.count == 1)
    }

    @Test func anEditToSomethingDeletedElsewhereIsReported() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { $0.insert(Item(title: "Return the parcel")) }
        try await settle([mac, phone])
        try mac.edit { context in
            for item in try context.fetch(FetchDescriptor<Item>()) { context.delete(item) }
        }
        try await mac.sync()
        try phone.edit { context in try #require(try context.fetch(FetchDescriptor<Item>()).first).body = "too late" }
        try await phone.sync()
        #expect(phone.lostEdits == ["The item “Return the parcel”"])
        #expect(try phone.all(Item.self).isEmpty)
    }

    @Test func whenTheHistoryNoLongerReachesItEditsAreStillSentAndDeletionsKept() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { context in
            context.insert(Item(title: "Return the parcel", list: .action))
            context.insert(Item(title: "Book the boiler service", list: .action))
        }
        try await settle([mac, phone])
        var problems: [String] = []
        mac.sync.problem = { problems.append($0) }

        let context = ModelContext(mac.container)
        let items = try context.fetch(FetchDescriptor<Item>())
        try #require(items.first { $0.title == "Return the parcel" }).body = "Drop it at the post office."
        context.insert(Item(title: "Order printer ink", list: .action))
        for item in items where item.title == "Book the boiler service" { context.delete(item) }
        try context.save()
        try context.deleteHistory(HistoryDescriptor<DefaultHistoryTransaction>())
        mac.sync.captureLocalChanges()
        try await settle([mac, phone])

        #expect(try phone.item("Return the parcel")?.body == "Drop it at the post office.")
        #expect(try phone.item("Order printer ink") != nil)
        #expect(try phone.item("Book the boiler service") != nil, "a deletion the history lost stays elsewhere")
        #expect(problems == [TasksSync.lostHistoryWords])

        try mac.edit { context in try #require(try context.fetch(FetchDescriptor<Item>()).first { $0.title == "Order printer ink" }).body = "Black" }
        try await settle([mac, phone])
        #expect(try phone.item("Order printer ink")?.body == "Black", "sync reads on from the latest save")
        #expect(problems.count == 1)
    }

    @Test func aNewDeviceTakesTheBuiltInsAlreadyInICloud() async throws {
        let mac = try SyncedDevice(server)
        try await mac.sync()
        try await mac.sync()
        try mac.edit { context in
            let calls = try context.context(named: "Calls")
            calls.name = "Phone calls"
            calls.modifiedAt = .now
            let settings = try #require(try context.fetch(FetchDescriptor<AppSettings>()).first)
            settings.dueNotificationTime = 8 * 60
            settings.modifiedAt = .now
        }
        try await mac.sync()

        let phone = try SyncedDevice(server)
        try await settle([phone, mac])
        let names = try phone.all(Context.self).map(\.name).sorted()
        #expect(names == ["Errands", "Meetings", "Phone calls"])
        #expect(try phone.all(AppSettings.self).map(\.dueNotificationTime) == [8 * 60])
        #expect(try mac.all(Context.self).count == Context.builtIn.count)
        #expect(server.records(zone: zone).keys.filter { $0.type == "Context" }.count == Context.builtIn.count)
    }

    @Test func twoDevicesStartingTogetherShareOneSetOfBuiltIns() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await settle([mac, phone])
        #expect(server.records(zone: zone).keys.filter { $0.type == "Context" }.count == Context.builtIn.count)
        #expect(server.records(zone: zone).keys.filter { $0.type == "AppSettings" }.count == 1)
        #expect(try mac.all(Context.self).count == Context.builtIn.count)
        #expect(try phone.all(Context.self).count == Context.builtIn.count)
    }

    @Test func whatWasInTheStoreBeforeSyncIsSent() async throws {
        let mac = try SyncedDevice(server) { context in
            context.insert(Item(title: "Made before sync"))
        }
        let phone = try SyncedDevice(server)
        try await settle([mac, phone])
        #expect(try phone.item("Made before sync") != nil)
    }

    @Test func anEditSavedAnywhereIsPickedUpWithoutBeingAsked() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await settle([mac, phone])
        let context = ModelContext(mac.container)
        context.insert(Item(title: "Saved by a page"))
        try context.save()
        // Read shortly after the save; the main actor may be busy with other tests meanwhile.
        for _ in 0..<50 where mac.sync.pendingCount == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(mac.sync.pendingCount == 1)
        try await settle([mac, phone])
        #expect(try phone.item("Saved by a page") != nil)
    }

    @Test func editsWaitingToGoSurviveARelaunch() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try await settle([mac, phone])
        mac.engine.isOffline = true
        try mac.edit { $0.insert(Item(title: "Written on the train")) }
        try mac.relaunch()
        try await settle([mac, phone])
        #expect(try phone.item("Written on the train") != nil)
    }

    @Test func aReferenceToSomethingNotYetArrivedIsLinkedWhenItDoes() async throws {
        let mac = try SyncedDevice(server)
        let phone = try SyncedDevice(server)
        try mac.edit { context in
            let project = context.insertProject("Garden")
            for n in 1...4 {
                let item = Item(title: "Step \(n)", list: .action)
                context.insert(item)
                item.parent = project
            }
        }
        try await mac.sync()
        // Pages of one record, so items can arrive before their project.
        phone.engine.pageSize = 1
        try await settle([phone, mac])
        let items = try phone.all(Item.self).filter { !$0.isProject }
        #expect(items.count == 4 && items.allSatisfy { $0.project?.title == "Garden" })
        #expect(!phone.sync.hasPendingChanges)
    }

    @Test func recordsWithFieldsAndTypesNoLongerInTheModelAreReadWithoutThem() async throws {
        let goal = UUID()
        let item = UUID()
        _ = try server.modify(
            zone: zone,
            batch: SyncBatch(
                saves: [
                    ServerRecord(id: RecordID(type: "Goal", name: goal.uuidString), tag: nil, fields: ["title": .string("Run a half marathon")]),
                    ServerRecord(
                        id: RecordID(type: "Item", name: item.uuidString), tag: nil,
                        fields: [
                            "title": .string("Book a physio"), "bucketRaw": .string(Bucket.action.rawValue),
                            "tags": .strings(["health"]), "goal": .uuid(goal),
                        ]),
                    ServerRecord(
                        id: RecordID(type: "Area", name: UUID().uuidString), tag: nil,
                        fields: ["name": .string("Health"), "notes": .string("Knee rehab")]),
                ], deletes: [], atomic: false))
        let phone = try SyncedDevice(server)
        try await settle([phone])
        let arrived = try #require(try phone.item("Book a physio"))
        #expect(arrived.id == item && arrived.bucket == .action)
        #expect(try phone.all(Area.self).map(\.name) == ["Health"])
        #expect(phone.lostEdits.isEmpty && !phone.sync.hasPendingChanges)
    }
}
