import AppKit
import SwiftData
import SwiftUI
import TasksCore

/// The main window's middle column: the page chosen in the sidebar, or what's searched for, a
/// point below the toolbar, where the window draws its line, with the weekly review's bar under it
/// while a review is going on. Each page is its own controller, made when it's shown. While the
/// window is open, the column also keeps the app up to date: with what was saved from outside the
/// app and the day whenever the app comes to the front, the notifications when the day or another
/// device changes things, the calendars every `CalendarFeed.checkMinutes` minutes, and Settings
/// when a command asks for a pane. The sheets and panels the window shows are SwiftUI's, in
/// `MainPresentations`, behind the page.
final class ListColumn: NSViewController {
    private let model: AppModel
    /// Where the page goes, above the review bar while there's one.
    private let pageArea = NSView()
    private let reviewBar: NSHostingView<StoreContent<ReviewBar>>
    private var page: NSViewController?
    private var shown: Shown?
    private var abovePageBottom: NSLayoutConstraint?
    private var aboveReviewBar: NSLayoutConstraint?
    private var calendarTimer: Timer?
    private var activation: NSObjectProtocol?
    private var hasAppeared = false

    /// What the page on screen was made for: a page, and whether it shows search's results instead.
    private nonisolated struct Shown: Equatable, Sendable {
        let page: Page
        let searches: Bool
    }

    init(model: AppModel) {
        self.model = model
        reviewBar = NSHostingView(rootView: StoreContent(model: model) { ReviewBar() })
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    override func loadView() {
        let view = NSView()
        let presentations = NSHostingView(rootView: StoreContent(model: model) { MainPresentations() })
        presentations.sizingOptions = []
        for part in [presentations, pageArea, reviewBar] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        pageArea.additionalSafeAreaInsets = NSEdgeInsets(top: 1, left: 0, bottom: 0, right: 0)
        let abovePageBottom = pageArea.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        let aboveReviewBar = pageArea.bottomAnchor.constraint(equalTo: reviewBar.topAnchor)
        NSLayoutConstraint.activate([
            presentations.topAnchor.constraint(equalTo: view.topAnchor),
            presentations.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            presentations.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            presentations.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageArea.topAnchor.constraint(equalTo: view.topAnchor),
            pageArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            reviewBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            reviewBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            reviewBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        self.abovePageBottom = abovePageBottom
        self.aboveReviewBar = aboveReviewBar
        self.view = view
        showReviewBar(model.isReviewing)
        show(Shown(page: model.page, searches: !model.isSearchEmpty))
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !hasAppeared else { return }
        hasAppeared = true
        model.cloudSync.start()
        model.updateNotifications()
        keepUpToDate()
    }

    /// Shows the page for `wanted`, unless it's on screen already. The window's subtitle is
    /// cleared for the new page to set its own.
    private func show(_ wanted: Shown) {
        guard wanted != shown else { return }
        shown = wanted
        let next = controller(for: wanted)
        if let page {
            page.view.removeFromSuperview()
            page.removeFromParent()
        }
        view.window?.subtitle = ""
        addChild(next)
        next.view.frame = pageArea.bounds
        next.view.autoresizingMask = [.width, .height]
        pageArea.addSubview(next.view)
        page = next
    }

    /// The page's controller: its own for a page drawn in AppKit, and for the Journal, the page in
    /// SwiftUI, which gives the window's title and subtitle itself.
    private func controller(for wanted: Shown) -> NSViewController {
        if wanted.searches { return SearchPage(model: model) }
        switch wanted.page {
        case .agenda: return AgendaPage(model: model)
        case .inbox: return InboxPage(model: model)
        case .actions: return ActionsPage(model: model)
        case .waiting: return WaitingPage(model: model)
        case .someday: return SomedayPage(model: model)
        case .reference: return ReferencePage(model: model)
        case .meetings: return ReferencePage(model: model, showsMeetings: true)
        case .trash: return TrashPage(model: model)
        case .overview: return OverviewController(model: model)
        case .journal:
            let page = NSHostingController(rootView: StoreContent(model: model) { JournalView() })
            page.sizingOptions = []
            page.sceneBridgingOptions = [.title]
            return page
        }
    }

    private func showReviewBar(_ shows: Bool) {
        reviewBar.isHidden = !shows
        abovePageBottom?.isActive = !shows
        aboveReviewBar?.isActive = shows
    }

    private func keepUpToDate() {
        let model = model
        whenChanged {
            Shown(page: model.page, searches: !model.isSearchEmpty)
        } then: { [weak self] in
            self?.show($0)
        }
        whenChanged {
            model.isReviewing
        } then: { [weak self] in
            self?.showReviewBar($0)
        }
        whenChanged {
            model.cloudSync.revision
        } then: { _ in
            model.refreshReview()
            model.updateNotifications()
        }
        whenChanged {
            model.today
        } then: { _ in
            model.updateNotifications()
            CalendarFeed.shared.reload()
        }
        keepUpdated { [weak self] in
            guard let self else { return }
            let minutes = CalendarFeed.shared.checkMinutes
            DispatchQueue.main.async { self.checkCalendars(every: minutes) }
        }
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                model.readOutsideSaves()
                model.refreshToday()
                model.updateNotifications()
                CalendarFeed.shared.refresh()
            }
        }
    }

    /// Asks the calendars for what's changed every `minutes` minutes from now.
    private func checkCalendars(every minutes: Int) {
        calendarTimer?.invalidate()
        calendarTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { _ in
            MainActor.assumeIsolated { CalendarFeed.shared.refresh() }
        }
    }
}

/// The main window's sheets and panels: restoring and exporting, an item's, the key card, clearing
/// what's done, and the welcome, offered once when the Inbox is empty, and after it, the Mac's
/// question about access to the calendars. It also keeps the area the
/// lists are narrowed to one that's still there.
struct MainPresentations: View {
    @Environment(AppModel.self) private var model
    @Query(filter: InboxList.open) private var inbox: [Item]
    @Query(sort: \Area.sortOrder) private var areas: [Area]
    @AppStorage("brain-dump-offered") private var welcomed = false
    @State private var welcoming = false

    var body: some View {
        @Bindable var model = model
        Color.clear
            .onChange(of: areas.map(\.id)) { _, ids in
                if let area = model.area, !ids.contains(area) { model.area = nil }
            }
            .exportPanels()
            .itemSheets()
            .sheet(isPresented: $model.showsKeyCard) { KeyCard() }
            .sheet(isPresented: $model.isClearingDone) { ClearDoneSheet() }
            .sheet(isPresented: $welcoming, onDismiss: { CalendarFeed.shared.askIfNeeded() }) { WelcomeSheet() }
            .task {
                if WelcomeSheet.isForced {
                    welcoming = true
                    return
                }
                let isFirst = !welcomed
                welcomed = true
                if isFirst, inbox.isEmpty { welcoming = true } else { CalendarFeed.shared.askIfNeeded() }
            }
    }
}
