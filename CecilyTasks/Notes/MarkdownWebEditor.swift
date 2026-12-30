import AppKit
import CecilyKit
import OSLog
import Observation
import SwiftUI
import TasksCore
import UniformTypeIdentifiers
import WebKit

/// The Markdown editor: CodeMirror 6 with ProseMark in a web view (`Editor/`, built into
/// `editor.js`). Markdown renders as it's typed and its symbols show where the cursor is. The text
/// stays plain Markdown, exactly as typed. It loads nothing from the network, fills the space it's
/// given and scrolls inside itself, and opens web and email links in the apps chosen for them
/// (`LinkApps`). With `links`, typing `[[` offers items and areas to link to, and links to them
/// show their current titles and open them. A web address pasted over selected text makes it a
/// link. With `takeFiles`, files pasted or dropped into it go there, not into the text.
/// `textScale` sizes its text from the system's body size, times how far notes are zoomed on this
/// Mac (View ▸ Zoom In, kept under `zoomKey`), and with `firstLineIsTitle` its first line shows
/// larger and bold. An Escape the editor doesn't use itself (to close its suggestions
/// or search) goes on up the responder chain as Cancel, to what holds the editor, such as quick
/// entry's panel, which closes. The Format menu's commands and Select All are first-responder actions it
/// runs with the editor's own commands, so the menu has them only while it has the keyboard.
/// `endEditing` is told when it loses the cursor. Tab and ⇧Tab indent, and ⌃Tab and ⇧⌃Tab move
/// on. Edit ▸ Find's commands run the editor's own find, in a bar at its top.
struct MarkdownWebEditor: View {
    @Binding var text: String
    /// Whether the cursor goes in it as soon as it's ready.
    var focusesOnOpen = false
    /// What shows while it's empty.
    var placeholder: String?
    /// What finds, names and opens links to items and areas.
    var links: (any NoteLinking)?
    /// The item whose notes these are, which isn't offered as a link.
    var noteID: UUID?
    /// What takes files pasted or dropped into it.
    var takeFiles: (([PastedFile]) -> Void)?
    var textScale: CGFloat = 1
    var firstLineIsTitle = false
    /// The space kept to the right of the text, with the scroll bar at the view's edge.
    var trailingMargin: CGFloat = 0
    var endEditing: (() -> Void)?
    @AppStorage(MarkdownWebEditor.zoomKey) private var zoom = NotesZoom.actualSize

    /// Where how far notes are zoomed is kept in the app's defaults.
    static let zoomKey = "notes-zoom"

    var body: some View {
        MarkdownWebView(
            text: $text, focusesOnOpen: focusesOnOpen, placeholder: placeholder, links: links, noteID: noteID, takeFiles: takeFiles,
            look: MarkdownWebCoordinator.Look(
                textScale: textScale * NotesZoom.clamped(zoom), firstLineIsTitle: firstLineIsTitle, trailingMargin: trailingMargin),
            endEditing: endEditing)
    }
}

/// What the notes editor asks about links to items and areas.
@MainActor
protocol NoteLinking: AnyObject {
    /// The items and areas to offer for what's been typed after `[[`.
    func linkTargets(matching query: String, excluding: UUID?) -> [NoteLink.Target]
    /// The links' targets as they are now, by link URL.
    func linkTitles(_ urls: [String]) -> [String: (title: String?, isGone: Bool)]
    func open(_ link: NoteLink)
}

/// A file pasted or dropped into the editor: its name, and its contents, or nil when it's bigger
/// than an attachment can be.
struct PastedFile {
    let name: String
    let data: Data?
}

final class MarkdownWebCoordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var text: Binding<String>
    weak var webView: WKWebView?
    /// The text the editor last had, so a change from it isn't sent back.
    var shown = ""
    var focusesOnOpen = false
    var placeholder: String?
    weak var links: (any NoteLinking)?
    var noteID: UUID?
    var takeFiles: (([PastedFile]) -> Void)?
    var look = Look()
    var endEditing: (() -> Void)?
    private var isReady = false
    /// Whether the page is ready but waits to be in a window before it's set up.
    private var waitsForWindow = false

    /// How the text is sized: a multiple of the system's body size, and whether the first line
    /// is larger and bold; and the space kept to its right.
    struct Look: Equatable {
        var textScale: CGFloat = 1
        var firstLineIsTitle = false
        var trailingMargin: CGFloat = 0
    }
    private let opened = ContinuousClock.now
    private let log = Logger(subsystem: "com.ligertwood.cecily.tasks", category: "editor")

    init(text: Binding<String>) {
        self.text = text
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            pageIsReady()
        case "blur":
            endEditing?()
        case "moveFocus":
            guard let webView, let window = webView.window else { return }
            if body["backward"] as? Bool == true {
                window.selectKeyView(preceding: webView)
            } else {
                window.selectKeyView(following: webView)
            }
        case "escape":
            (webView as? EditorWebView)?.passCancel()
        case "change":
            guard let value = body["text"] as? String else { return }
            shown = value
            if text.wrappedValue != value { text.wrappedValue = value }
        case "openLink":
            guard let string = body["url"] as? String else { return }
            if let link = NoteLink(string) {
                links?.open(link)
            } else if let url = URL(string: string), ["http", "https", "mailto"].contains(url.scheme?.lowercased()) {
                Self.open(url)
            }
        case "findLinks":
            guard let id = body["id"] as? Int, let query = body["query"] as? String else { return }
            let targets = (links?.linkTargets(matching: query, excluding: noteID) ?? []).map { target in
                ["title": target.title, "place": target.place, "markdown": NoteLink.markdown(title: target.title, url: target.link.url)]
            }
            call("cecily.linksFound(id, targets)", ["id": id, "targets": targets])
        case "resolveLinks":
            guard let urls = body["urls"] as? [String], let links else { return }
            let titles = links.linkTitles(urls).mapValues { target -> [String: Any] in
                ["title": target.title ?? NSNull(), "isGone": target.isGone]
            }
            call("cecily.setLinkTitles(titles)", ["titles": titles])
        case "files":
            guard let files = body["files"] as? [[String: Any]] else { return }
            takeFiles?(files.map(Self.pastedFile))
        default:
            break
        }
    }

    /// Sets the page up once it's loaded and in a window: its look, its text, its placeholder and
    /// whether it takes files, and the cursor when it takes it on opening. A page loaded before it's
    /// in a window, as the one `EditorPool` keeps waiting is, is set up when it's shown.
    func pageIsReady() {
        isReady = true
        guard webView?.window != nil else {
            waitsForWindow = true
            return
        }
        waitsForWindow = false
        let elapsed = ContinuousClock.now - opened
        log.notice("Editor ready in \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
        sendTheme()
        send(text.wrappedValue)
        if let placeholder {
            webView?.callAsyncJavaScript("cecily.setPlaceholder(text)", arguments: ["text": placeholder], in: nil, in: .page) { _ in }
        }
        if takeFiles != nil { call("cecily.setTakesFiles(value)", ["value": true]) }
        if focusesOnOpen, !fieldHasCursor { focus() }
    }

    /// The web view is in a window now: a page ready before it was is set up.
    func didMoveToWindow() {
        if waitsForWindow, webView?.window != nil { pageIsReady() }
    }

    /// A file as the page sends it, named with its type's extension when its name has none.
    private static func pastedFile(_ file: [String: Any]) -> PastedFile {
        var name = (file["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Pasted file"
        if (name as NSString).pathExtension.isEmpty, let type = (file["type"] as? String).flatMap({ UTType(mimeType: $0) }),
            let ext = type.preferredFilenameExtension
        {
            name += ".\(ext)"
        }
        return PastedFile(name: name, data: (file["data"] as? String).flatMap { Data(base64Encoded: $0) })
    }

    /// Shows `value` in the editor, unless it's what's there already.
    func send(_ value: String) {
        guard isReady, value != shown, let webView else { return }
        shown = value
        webView.callAsyncJavaScript("cecily.setText(text)", arguments: ["text": value], in: nil, in: .page) { _ in }
    }

    private func call(_ script: String, _ arguments: [String: Any]) {
        guard isReady, let webView else { return }
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { _ in }
    }

    /// Whether a text field in the window has the cursor.
    private var fieldHasCursor: Bool {
        webView?.window?.firstResponder is NSTextView
    }

    /// Puts the cursor in the editor.
    func focus() {
        guard isReady, let webView else { return }
        webView.window?.makeFirstResponder(webView)
        webView.callAsyncJavaScript("cecily.focus()", arguments: [:], in: nil, in: .page) { _ in }
    }

    func sendTheme() {
        guard isReady, let webView else { return }
        var theme = Self.theme(for: webView)
        if let size = theme["fontSize"] as? CGFloat { theme["fontSize"] = size * look.textScale }
        theme["titleLine"] = look.firstLineIsTitle
        theme["heading1"] = NotesStyle.heading1
        theme["heading2"] = NotesStyle.heading2
        webView.callAsyncJavaScript("cecily.setTheme(theme)", arguments: ["theme": theme], in: nil, in: .page) { _ in }
        webView.callAsyncJavaScript(
            "document.body.style.paddingRight = margin + 'px'", arguments: ["margin": look.trailingMargin], in: nil, in: .page
        ) { _ in }
    }

    /// The system's colours and text size, as the page wants them: the size of a row's title
    /// (`Font.text(.row)`), to match the page the notes are in.
    static func theme(for view: WKWebView) -> [String: Any] {
        var theme: [String: Any] = [:]
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            theme = [
                "label": css(.labelColor), "secondary": css(.secondaryLabelColor), "dimmed": css(.tertiaryLabelColor),
                "accent": css(.controlAccentColor), "selection": css(.selectedTextBackgroundColor),
                "separator": css(.separatorColor), "fill": css(.tertiarySystemFill),
                "fontSize": NSFont.text(.row).pointSize,
            ]
        }
        return theme
    }

    static func css(_ color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return "inherit" }
        return String(
            format: "rgba(%.0f, %.0f, %.0f, %.3f)", rgb.redComponent * 255, rgb.greenComponent * 255, rgb.blueComponent * 255, rgb.alphaComponent)
    }

    static func open(_ url: URL) { LinkApps.open(url) }

    /// If the page's process stops, the page is loaded again, and the text put back in it.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log.error("The editor's page stopped; loading it again")
        isReady = false
        shown = ""
        webView.reload()
    }

    /// The page itself is the only thing it loads; anything else is a link, for the browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if url.isFileURL { return .allow }
        if ["http", "https", "mailto"].contains(url.scheme?.lowercased()) { Self.open(url) }
        return .cancel
    }

    static func makeWebView(_ coordinator: MarkdownWebCoordinator) -> WKWebView {
        EditorPool.webView(for: coordinator)
    }
}

/// Editors made ahead of time, so one opens with its page already loaded: one waits, loaded,
/// out of any window, and once it's taken another is made a moment later. A waiting page whose
/// process stops is dropped and made again. None is made while the app's tests run.
@MainActor
enum EditorPool {
    private static var spare: Spare?
    private static var refill: Task<Void, Never>?
    private static var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    /// A web view with the editor's page, waiting to be taken: what its page has said so far.
    private final class Spare: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let webView: EditorWebView
        let messages: WeakHandler
        private(set) var isReady = false

        override init() {
            let configuration = WKWebViewConfiguration()
            let messages = WeakHandler()
            configuration.userContentController.add(messages, name: "cecily")
            configuration.websiteDataStore = .nonPersistent()
            webView = EditorWebView(frame: .zero, configuration: configuration)
            self.messages = messages
            super.init()
            messages.target = self
            webView.navigationDelegate = self
            webView.setValue(false, forKey: "drawsBackground")
            webView.setAccessibilityIdentifier("MarkdownEditor")
            if let page = Bundle.main.url(forResource: "editor", withExtension: "html") {
                webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if (message.body as? [String: Any])?["type"] as? String == "ready" { isReady = true }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            MainActor.assumeIsolated { EditorPool.drop(self) }
        }
    }

    /// The waiting web view, or a new one when none waits, handed to `coordinator`, which hears
    /// its page from then on.
    static func webView(for coordinator: MarkdownWebCoordinator) -> EditorWebView {
        let taken = spare ?? Spare()
        spare = nil
        taken.messages.target = coordinator
        taken.webView.navigationDelegate = coordinator
        taken.webView.coordinator = coordinator
        coordinator.webView = taken.webView
        if taken.isReady { coordinator.pageIsReady() }
        prepare(after: .milliseconds(300))
        return taken.webView
    }

    /// Makes the editor that waits, after `delay`, when none does.
    static func prepare(after delay: Duration = .zero) {
        guard !isTesting else { return }
        refill?.cancel()
        refill = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, spare == nil else { return }
            spare = Spare()
        }
    }

    private static func drop(_ dead: Spare) {
        guard spare === dead else { return }
        spare = nil
        prepare(after: .seconds(1))
    }
}

/// A web view that passes the system's colours to the page again when light or dark changes.
/// On the Mac, while it has the keyboard, the editor's own ⌘ keys go to the page before the
/// menus see them. Edit ▸ Find's commands run the editor's own find.
final class EditorWebView: WKWebView {
    weak var coordinator: MarkdownWebCoordinator?

    /// The editor that has the keyboard in the window in front, if one does.
    static var withKeyboard: EditorWebView? {
        NSApp.keyWindow?.firstResponder as? EditorWebView
    }

    /// Runs one of Edit ▸ Find's commands in the editor's own find: showing its bar, with the
    /// cursor in its field, finding the next or previous match, or finding what's selected.
    func find(_ action: NSTextFinder.Action) {
        let name =
            switch action {
            case .showFindInterface: "find"
            case .nextMatch: "next"
            case .previousMatch: "previous"
            case .setSearchString: "useSelection"
            default: ""
            }
        guard !name.isEmpty else { return }
        window?.makeFirstResponder(self)
        callAsyncJavaScript("cecily.find(action)", arguments: ["action": name], in: nil, in: .page) { _ in }
    }

    /// Edit ▸ Find's commands, for the text.
    override func performTextFinderAction(_ sender: Any?) {
        guard let tag = (sender as? NSValidatedUserInterfaceItem)?.tag, let action = NSTextFinder.Action(rawValue: tag) else { return }
        find(action)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(performTextFinderAction(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.didMoveToWindow()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        coordinator?.sendTheme()
    }

    /// Whether `event` is the Mac's key for moving between an app's windows, ⌘` or ⇧⌘`.
    private static func movesBetweenWindows(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        return (modifiers == .command || modifiers == [.command, .shift]) && ["`", "~"].contains(event.charactersIgnoringModifiers ?? "")
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        Self.movesBetweenWindows(event) ? false : super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if Self.movesBetweenWindows(event) {
            nextResponder?.keyDown(with: event)
        } else {
            super.keyDown(with: event)
        }
    }

    // The Format menu's commands, which run the editor's own.
    @objc func formatBold(_ sender: Any?) { format("bold") }
    @objc func formatItalic(_ sender: Any?) { format("italic") }
    @objc func formatStrikethrough(_ sender: Any?) { format("strikethrough") }
    @objc func formatCode(_ sender: Any?) { format("code") }
    @objc func formatLink(_ sender: Any?) { format("link") }

    private func format(_ name: String) {
        callAsyncJavaScript("cecily.format(name)", arguments: ["name": name], in: nil, in: .page) { _ in }
    }

    /// For an Escape the editor didn't take, once the page has taken the cursor out of the text:
    /// in an item's window, a journal entry's or the main window, gives the keyboard to the
    /// window's list, or with
    /// none, takes it from the editor, making the editor the window's first control, where Tab
    /// goes from the window; elsewhere, in a sheet or quick entry, sends Cancel up the responder
    /// chain.
    func passCancel() {
        if let window,
            window.windowController is ItemWindowController || window.windowController is JournalEntryWindowController
                || window === MainWindow.window
        {
            if let list = ListTableView.list(in: window) {
                window.makeFirstResponder(list)
                return
            }
            window.initialFirstResponder = self
            window.makeFirstResponder(nil)
            return
        }
        nextResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: self)
    }

    /// The context menu's text commands: Cut, Copy, Paste, Delete and Select All, in place of
    /// the page's own Cut, Copy and Paste.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let replaced = menu.items.indices.filter { Self.isPageClipboardItem(menu.items[$0]) }
        let position = replaced.first ?? 0
        for index in replaced.reversed() { menu.removeItem(at: index) }
        var items = TextEditingMenu.items(target: self)
        if replaced.isEmpty, !menu.items.isEmpty { items.append(.separator()) }
        for (offset, item) in items.enumerated() { menu.insertItem(item, at: position + offset) }
    }

    private static let pageClipboardIdentifiers: Set<String> = [
        "WKMenuItemIdentifierCut", "WKMenuItemIdentifierCopy", "WKMenuItemIdentifierPaste",
    ]

    private static func isPageClipboardItem(_ item: NSMenuItem) -> Bool {
        if let identifier = item.identifier?.rawValue, pageClipboardIdentifiers.contains(identifier) { return true }
        return ["Cut", "Copy", "Paste"].contains(item.title)
    }

    /// Selects all the notes with the editor's own command, whether or not every line is drawn.
    override func selectAll(_ sender: Any?) {
        window?.makeFirstResponder(self)
        callAsyncJavaScript("cecily.selectAll()", arguments: [:], in: nil, in: .page) { _ in }
    }
}

/// Holds the coordinator weakly, so the page's message handler doesn't keep it alive.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

struct MarkdownWebView: NSViewRepresentable {
    @Binding var text: String
    let focusesOnOpen: Bool
    let placeholder: String?
    let links: (any NoteLinking)?
    let noteID: UUID?
    let takeFiles: (([PastedFile]) -> Void)?
    let look: MarkdownWebCoordinator.Look
    let endEditing: (() -> Void)?

    func makeCoordinator() -> MarkdownWebCoordinator { MarkdownWebCoordinator(text: $text) }

    func makeNSView(context: NSViewRepresentableContext<Self>) -> WKWebView {
        context.coordinator.focusesOnOpen = focusesOnOpen
        context.coordinator.placeholder = placeholder
        context.coordinator.links = links
        context.coordinator.noteID = noteID
        context.coordinator.takeFiles = takeFiles
        context.coordinator.look = look
        context.coordinator.endEditing = endEditing
        return MarkdownWebCoordinator.makeWebView(context.coordinator)
    }

    func updateNSView(_ webView: WKWebView, context: NSViewRepresentableContext<Self>) {
        context.coordinator.text = $text
        context.coordinator.links = links
        context.coordinator.noteID = noteID
        context.coordinator.takeFiles = takeFiles
        context.coordinator.endEditing = endEditing
        if context.coordinator.look != look {
            context.coordinator.look = look
            context.coordinator.sendTheme()
        }
        context.coordinator.send(text)
    }
}
