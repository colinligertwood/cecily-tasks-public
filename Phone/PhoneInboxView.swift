import SwiftData
import SwiftUI
import TasksCore

/// Everything captured and not yet decided, by when it came in (Today, Yesterday, This Week,
/// Earlier), with what's been done today struck through. A row opens its item, and is swiped as
/// every list's are.
struct PhoneInboxView: View {
    @Environment(TasksDay.self) private var day
    @Environment(PhoneViewChoices.self) private var choices
    @State private var opened: UUID?
    /// When the Inbox was last emptied, kept on the device.
    @AppStorage("inbox-emptied") private var emptiedAt: Double = 0
    @Query(filter: InboxList.items) private var inbox: [Item]

    var body: some View {
        let groups = groups
        PhoneItemTable(
            sections: groups.map { group in
                PhoneTableSection(
                    id: group.period.name, place: Self.place, lines: [.init(name: group.period.name)], entries: group.rows.map(PhoneTableEntry.item),
                    group: DropGroup(id: "inbox-\(group.period.id)", headings: []))
            }, open: { opened = $0 }
        )
        .overlay {
            if groups.isEmpty {
                PhoneEmptyList(title: EmptyScreen.inbox.words(on: day.today).title, symbol: "tray", description: emptiedLine)
            }
        }
        .onChange(of: inbox.count { $0.status == .open }) { before, now in
            if before > 0, now == 0 { emptiedAt = Date.now.timeIntervalSince1970 }
        }
        .navigationTitle("Inbox")
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationDestination(item: $opened) { PhoneItemView(id: $0) }
        .phoneViewMenu()
    }

    /// Where its tasks' arrows open their subtasks: the whole Inbox, as its rows are made before
    /// they're put under when they came in.
    private static let place = "inbox"

    /// The Inbox's rows by when the row at the top of each came in, each in its order.
    private var groups: [(period: InboxList.Period, rows: [ListRow])] {
        let shown = inbox.filter { $0.isListed(today: day.today, doneSince: choices.doneSince(in: day)) }
        let rows = choices.rows(shown.sorted(by: Item.inListOrder), standsAlone: true, in: day, place: Self.place)
        return InboxList.byPeriod(rows, today: day.today, boundary: day.boundary, in: .current)
    }

}

extension PhoneInboxView {
    /// When the Inbox was cleared, "Cleared this morning.", once it's been emptied here, or else the
    /// day's line.
    fileprivate var emptiedLine: String {
        InboxList.emptiedLine(
            at: emptiedAt > 0 ? Date(timeIntervalSince1970: emptiedAt) : nil, today: day.today, now: .now, boundary: day.boundary, in: .current)
    }
}
