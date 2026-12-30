import SwiftData
import SwiftUI
import TasksCore

/// The pages under More.
enum PhoneScreen: String {
    case search = "Search"
    case agenda = "Agenda"
    case waiting = "Waiting"
    case inbox = "Inbox"
    case actions = "Tasks"
    case someday = "Someday"
    case reference = "Notes"
    case meetings = "Meetings"
    case trash = "Trash"
    case settings = "Settings"

    /// The pages as More groups them: Search, the lists in the Mac sidebar's groups, and Settings.
    static let groups: [[PhoneScreen]] = [
        [.search], [.agenda, .waiting], [.inbox, .actions, .someday], [.reference, .meetings], [.trash], [.settings],
    ]

    /// The list it shows, as the Mac's sidebar names it; nil for Search and Settings.
    var page: Page? {
        switch self {
        case .search, .settings: nil
        case .agenda: .agenda
        case .waiting: .waiting
        case .inbox: .inbox
        case .actions: .actions
        case .someday: .someday
        case .reference: .reference
        case .meetings: .meetings
        case .trash: .trash
        }
    }

    /// Its symbol: its list's, or Search's or Settings' own.
    var symbol: String {
        switch self {
        case .search: "magnifyingglass"
        case .settings: "gear"
        default: page?.symbol ?? ""
        }
    }

    /// Its page. The Inbox is read again when `outsideRevision` changes.
    @ViewBuilder func view(outsideRevision: Int) -> some View {
        switch self {
        case .search: PhoneSearchView()
        case .agenda: PhoneAgendaView()
        case .waiting: PhoneWaitingView()
        case .inbox: PhoneInboxView().id(outsideRevision)
        case .actions: PhoneActionsView()
        case .someday: PhoneSomedayView()
        case .reference: PhoneReferenceView()
        case .meetings: PhoneReferenceView(showsMeetings: true)
        case .trash: PhoneTrashView()
        case .settings: PhoneSettingsView()
        }
    }
}

/// The tabs.
enum PhoneTab: Hashable, CaseIterable {
    case agenda
    case inbox
    case more

    var name: String {
        switch self {
        case .agenda: "Agenda"
        case .inbox: "Inbox"
        case .more: "More"
        }
    }

    var symbol: String {
        switch self {
        case .agenda: "calendar"
        case .inbox: "tray"
        case .more: "ellipsis"
        }
    }
}

/// Agenda, the Inbox, and More for everything else, as tabs, each keeping its own pages, under a bar
/// with the tabs at its left and New Item apart at its right. The Inbox is read again when
/// `outsideRevision` changes, for what the Share Sheet added to it.
struct PhoneScreens: View {
    var outsideRevision = 0
    @State private var tab = PhoneTab.agenda
    @State private var isAdding = false
    @State private var isTyping = false

    var body: some View {
        ZStack {
            screen(.agenda) { PhoneAgendaView() }
            screen(.inbox) { PhoneInboxView().id(outsideRevision) }
            screen(.more) { PhoneMoreView(outsideRevision: outsideRevision) }
        }
        .overlay(alignment: .bottom) {
            PhoneTabBar(tab: $tab) { isAdding = true }
                .ignoresSafeArea(.keyboard)
        }
        .sheet(isPresented: $isAdding) { PhoneNewItemView() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
    }

    /// A tab's pages, shown while it's chosen, scrolling clear of the bar unless the keyboard is up.
    private func screen(_ shown: PhoneTab, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack { root() }
            .undoBar()
            .safeAreaPadding(.bottom, isTyping ? 0 : PhoneTabBar.clearance)
            .environment(\.barClearance, isTyping ? 0 : PhoneTabBar.clearance)
            .opacity(tab == shown ? 1 : 0)
            .allowsHitTesting(tab == shown)
            .accessibilityHidden(tab != shown)
    }
}

extension EnvironmentValues {
    /// How far a list scrolls clear of the bar at the foot of the screen, past its safe area.
    @Entry var barClearance: CGFloat = 0
}

extension View {
    /// A page's scrolling content, scrolled clear of the bar at the foot of the screen. A tab's
    /// pages are hosted by its navigation stack, which doesn't pass the bar's safe area padding on
    /// to them, so each page that scrolls adds the clearance itself.
    func clearOfBar() -> some View {
        modifier(ClearOfBar())
    }
}

private struct ClearOfBar: ViewModifier {
    @Environment(\.barClearance) private var clearance

    func body(content: Content) -> some View {
        content.contentMargins(.bottom, clearance, for: .scrollContent)
    }
}

/// The tabs on glass at the left, each its symbol, the chosen one highlighted, and New Item, a +,
/// on glass of its own at the right, all of them small.
private struct PhoneTabBar: View {
    @Binding var tab: PhoneTab
    let add: () -> Void

    static let height: CGFloat = 48
    /// How far the lists scroll clear of the bar.
    static let clearance: CGFloat = height + 8

    var body: some View {
        GlassEffectContainer {
            HStack {
                HStack(spacing: 0) {
                    ForEach(PhoneTab.allCases, id: \.self) { shown in
                        Button {
                            tab = shown
                        } label: {
                            Image(systemName: shown.symbol)
                                .font(.body.weight(.medium))
                                .frame(width: 56, height: Self.height - 8)
                                .background(tab == shown ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(tab == shown ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .accessibilityLabel(shown.name)
                        .accessibilityAddTraits(tab == shown ? .isSelected : [])
                    }
                }
                .padding(4)
                .glassEffect(.regular.interactive(), in: .capsule)
                Spacer()
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.body.weight(.medium))
                        .frame(width: Self.height, height: Self.height)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("New Item")
            }
        }
        .padding(.horizontal, 20)
    }
}

/// Search, every list, and Settings.
private struct PhoneMoreView: View {
    let outsideRevision: Int

    var body: some View {
        List {
            ForEach(PhoneScreen.groups, id: \.self) { group in
                Section {
                    ForEach(group, id: \.self) { screen in
                        NavigationLink {
                            screen.view(outsideRevision: outsideRevision)
                        } label: {
                            Label(screen.rawValue, systemImage: screen.symbol)
                        }
                    }
                }
            }
        }
        .clearOfBar()
        .navigationTitle("More")
        .toolbarTitleDisplayMode(.inlineLarge)
    }
}

/// A search field, always showing and ready for typing, over what it finds.
private struct PhoneSearchView: View {
    @State private var search = ""
    @State private var isSearching = true

    var body: some View {
        PhoneSearchResults(query: search)
            .searchable(text: $search, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
    }
}

/// What `query` finds: the calendars' events, then items whose titles, notes or attachments' names
/// have its words, by list. It's worked out once typing pauses, and again when items come or go
/// or sync changes them.
private struct PhoneSearchResults: View {
    let query: String
    @Environment(TasksDay.self) private var day
    @Environment(CloudSync.self) private var cloudSync
    @Query private var items: [Item]
    @State private var groups: [ItemSearch.Group] = []
    @State private var events: [CalendarEvent] = []
    @State private var opened: UUID?
    @State private var openedEvent: CalendarEvent?

    var body: some View {
        PhoneItemTable(sections: sections, open: { opened = $0 })
            .overlay {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    let words = EmptyScreen.search.words(on: day.today)
                    ContentUnavailableView(words.title, systemImage: "magnifyingglass", description: Text(words.line))
                } else if groups.isEmpty, events.isEmpty {
                    let words = EmptyScreen.searchNothing.words(on: day.today)
                    ContentUnavailableView(words.title, systemImage: "magnifyingglass", description: Text(words.line))
                }
            }
            .navigationTitle("Search")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(item: $opened) { PhoneItemView(id: $0) }
            .navigationDestination(item: $openedEvent) { PhoneEventView(event: $0) }
            .task(id: Searching(query: query, items: items.map(\.id), revision: cloudSync.revision, indexed: search?.revision ?? 0)) {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
                    groups = []
                    events = []
                    return
                }
                groups = ItemSearch.results(items, query: query, indexed: search?.excerpts(withWords: query))
                events = CalendarFeed.shared.isOn ? ItemSearch.events(CalendarFeed.shared.events, query: query, now: .now) : []
            }
    }

    /// The store's search index, which the results come from once it's ready.
    private var search: PhoneSearchIndex? { try? PhoneStore.shared.opened.get().search }

    /// What the results are worked out from: the query, the items, sync's revision and the
    /// index's.
    private struct Searching: Hashable {
        let query: String
        let items: [UUID]
        let revision: Int
        let indexed: Int
    }

    private var sections: [PhoneTableSection] {
        let calendar = events.map { event in
            PhoneRowText.entry(event, showsDay: true) { openedEvent = $0 }
        }
        return
            (calendar.isEmpty
            ? []
            : [
                PhoneTableSection(
                    id: "calendar", lines: [.init(name: AgendaEvents.heading)], entries: calendar, dropsBetween: false, drags: false)
            ])
            + groups.map { group in
                PhoneTableSection(
                    id: group.bucket.rawValue, lines: [.init(name: group.bucket.listName)],
                    entries: group.results.map { .item(ListRow(item: $0.item)) }, dropsBetween: false, drags: false)
            }
    }
}
