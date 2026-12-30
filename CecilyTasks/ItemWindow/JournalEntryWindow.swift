import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// The windows of written journal entries opened to edit, one for each entry, kept while it's
/// open.
@MainActor
enum JournalEntryWindows {
    private static var controllers: [UUID: JournalEntryWindowController] = [:]

    /// Brings the window of the entry with `id` forward, opening it when it isn't open: as a tab
    /// of the item window in front while items open in tabs, or else a window of its own.
    static func open(_ id: UUID, model: AppModel) {
        if let window = controllers[id]?.window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        guard let entry = model.journalEntry(id), entry.kind == .written else { return }
        let controller = JournalEntryWindowController(entry: entry, model: model)
        controllers[id] = controller
        guard let window = controller.window else { return }
        ItemTabs.place(window)
        controller.showWindow(nil)
        NSApp.activate()
    }

    /// The window of the entry with `id`, while it's open.
    static func window(of id: UUID) -> NSWindow? {
        controllers[id]?.window
    }

    fileprivate static func closed(_ id: UUID) {
        controllers[id] = nil
    }
}

/// Brings back the window of an entry that was open to edit when the app quit, while it's still
/// there to edit.
final class JournalEntryRestoration: NSObject, NSWindowRestoration {
    static func restoreWindow(
        withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder, completionHandler: @escaping (NSWindow?, (any Error)?) -> Void
    ) {
        MainActor.assumeIsolated {
            let id = (state.decodeObject(of: NSString.self, forKey: JournalEntryWindowController.restoredEntry) as String?).flatMap(UUID.init)
            guard let id, let model = AppDelegate.model else { return completionHandler(nil, nil) }
            JournalEntryWindows.open(id, model: model)
            completionHandler(JournalEntryWindows.window(of: id), nil)
        }
    }
}

/// The window of one written journal entry, edited as an open item's notes are: what it's about
/// and when it was written, over the Markdown editor at the window's full height, with the cursor
/// in it. What's typed is saved a moment after typing stops (`EntryDraft`), and when the window
/// closes the edit is one step of Undo ("Undo Edit Entry"); an entry closed empty is deleted.
/// It shares tabs with the item windows. The Item menu acts on no rows while it's in front.
final class JournalEntryWindowController: NSWindowController, NSWindowDelegate {
    let entryID: UUID
    let draft: EntryDraft
    private weak var model: AppModel?

    init(entry: JournalEntry, model: AppModel) {
        entryID = entry.id
        let draft = EntryDraft(container: model.container, entry: entry)
        self.draft = draft
        self.model = model
        let about = JournalEntryPage.about(entry, model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.title = about
        window.subtitle = "Journal Entry"
        window.tabbingIdentifier = ItemTabs.identifier
        window.tabbingMode = ItemTabs.isOn ? .preferred : .disallowed
        window.identifier = NSUserInterfaceItemIdentifier("journal-entry")
        window.contentMinSize = Spacing.leastOpenWindow
        window.isRestorable = true
        window.restorationClass = JournalEntryRestoration.self
        let path = WindowState()
        path.entry = entry.id
        let page = NSHostingController(
            rootView: StoreContent(model: model, path: path) {
                JournalEntryPage(draft: draft, about: about, at: entry.at ?? entry.createdAt, itemID: entry.itemID)
            })
        page.sizingOptions = []
        window.contentViewController = page
        window.setContentSize(NSSize(width: 720, height: 600))
        super.init(window: window)
        window.delegate = self
        WindowPaths.register(window, path: path, model: model)
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// Keeps which entry the window shows, for the app to bring the window back.
    func window(_ window: NSWindow, willEncodeRestorableState state: NSCoder) {
        state.encode(entryID.uuidString as NSString, forKey: Self.restoredEntry)
    }

    static let restoredEntry = "entry"

    /// Finishes the edit as the window closes, as a step of the main window's Undo, since this
    /// window's goes with it.
    func windowWillClose(_ notification: Notification) {
        model?.finish(draft, undoManager: MainWindow.window?.undoManager)
        JournalEntryWindows.closed(entryID)
    }
}

/// A written entry's page: what it's about, in the title's role, and when it was written, in
/// grey, over the Markdown editor filling the rest, with the cursor in it.
struct JournalEntryPage: View {
    let draft: EntryDraft
    let about: String
    let at: Date
    let itemID: UUID?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(about)
                    .font(.text(.title))
                    .lineLimit(2)
                Text(at, format: .dateTime.weekday(.wide).month(.wide).day().hour().minute())
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
            }
            if draft.entryID == nil {
                Text("This entry has been deleted.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MarkdownWebEditor(
                    text: Binding(get: { draft.current }, set: { draft.typed($0) }), focusesOnOpen: true, placeholder: "Write an entry",
                    links: model, noteID: itemID
                )
                .frame(maxHeight: .infinity)
            }
            if let problem = draft.problem {
                ProblemNote(problem)
            }
        }
        .padding(.horizontal, Spacing.wide)
        .padding(.top, Spacing.wide)
        .padding(.bottom, Spacing.wide)
    }

    /// What `entry` is about: its item's title then, or for one about the day, the day.
    static func about(_ entry: JournalEntry, model: AppModel) -> String {
        guard entry.itemID != nil else {
            return entry.localDay.map { JournalWords(year: model.today.year, calendar: .current).said($0) } ?? "The day"
        }
        return entry.itemTitle.isEmpty ? "Untitled" : entry.itemTitle
    }
}
