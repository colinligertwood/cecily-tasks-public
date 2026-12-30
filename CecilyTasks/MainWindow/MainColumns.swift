import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Whether the Mac's sidebar was hidden last, which the main window opens with.
enum SidebarHidden {
    static let key = "sidebar-hidden"
}

/// The main window's sidebar: the lists, each with its key when keys are shown, the Inbox with its
/// count and Agenda with a red dot while something on Today is overdue (`ListCounts`), and in the
/// weekly review, whether each list in it has been reviewed. At its foot, the review's progress
/// while one is open, and otherwise where the weekly review stands.
struct SidebarColumn: View {
    @Environment(AppModel.self) private var model
    @AppStorage(KeyHints.key) private var showsKeyHints = true
    @Query private var reviews: [ReviewRecord]
    @Query private var settings: [AppSettings]
    /// The items the lists count: those open, and those in the trash.
    @Query(filter: #Predicate<Item> { $0.statusRaw == "open" || $0.trashedAt != nil }) private var counted: [Item]

    private var rows: [SidebarRow] {
        let ticked = WeeklyReview.ticked(reviews)
        let counts = ListCounts(counted, today: model.today)
        let keys = KeyCommand.lists
        return Page.inSidebar.map { page in
            SidebarRow(
                page: page,
                key: showsKeyHints ? keys.first { $0.page == page }?.chord.map(KeyCommand.label) : nil,
                count: page.count(in: counts),
                overdue: page.showsOverdue(in: counts),
                reviewed: model.isReviewing ? page.reviewList.map(ticked.contains) : nil)
        }
    }

    /// Goes to `page`, chosen in the sidebar, with nothing selected or searched for: Agenda as the
    /// board while it's shown that way.
    private func choose(_ page: Page) {
        model.page = page == .agenda ? model.agendaPage : page
        model.selection = []
        model.searchText = ""
        model.isSearching = false
    }

    var body: some View {
        Sidebar(rows: rows, selection: model.page == .overview ? .agenda : model.page, model: model, choose: choose)
            .safeAreaInset(edge: .bottom) {
                if let settings = settings.first {
                    ReviewFoot(
                        ticked: model.isReviewing ? WeeklyReview.ticked(reviews).count : nil,
                        status: WeeklyReview.status(
                            reviews, reviewDay: settings.weeklyReviewWeekday, firstLaunch: settings.createdAt, today: model.today,
                            boundary: model.boundary, in: .current)
                    )
                    .padding(Spacing.medium)
                }
            }
    }
}

/// An item or event in its window, its details in the window's inspector.
struct OpenedPage: View {
    let opened: Opened

    var body: some View {
        switch opened {
        case .item(let id): ItemPage(itemID: id)
        case .event(let event): EventPage(event: event)
        }
    }
}

extension Page {
    /// Its count in the sidebar: the Inbox's, and none for the rest.
    func count(in counts: ListCounts) -> Int {
        self == .inbox ? counts.inbox : 0
    }

    /// Whether its row in the sidebar has the red dot: Agenda's, while something on Today is past
    /// its due date.
    func showsOverdue(in counts: ListCounts) -> Bool {
        self == .agenda && counts.overdue > 0
    }
}
