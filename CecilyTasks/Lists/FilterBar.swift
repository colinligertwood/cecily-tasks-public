import AppKit
import CecilyKit
import TasksCore

/// A list's filter bar, in a strip across its top, the same on every list: a Filter field, then
/// the page's narrowing pop-ups, each showing the one chosen (`ListChoices`), then Clear Filters
/// while anything narrows the list, and at its end, how the list is grouped. The Inbox, Tasks and
/// Someday have Context, Time Available, Energy and Due pop-ups, which share one filter
/// (`AppModel.actionsFilter`); Notes, Meetings, the Trash and the Journal have the field alone
/// (`AppModel.listWords`).
/// As the bar narrows, the pop-ups give way, from the last. The bar's field starts where the list's
/// rows do and its end lines up with theirs.
final class FilterBar: NSView, RowAligned, NSMenuDelegate, NSSearchFieldDelegate {
    /// What a bar narrows, and how.
    struct Parts {
        /// One of the bar's pop-ups: its name, for VoiceOver, and its choices, filled again as its
        /// menu opens.
        struct PopUp {
            let name: String
            let choices: () -> [ListChoice]
        }

        var words: () -> String
        var setWords: (String) -> Void
        /// How long typing pauses before what's typed narrows the list.
        var pause: Duration?
        var popUps: [PopUp] = []
        var isNarrowed: () -> Bool
        var clearTitle: String
        var clear: () -> Void
        var groupings: (() -> [ListChoice])?
    }

    private let parts: Parts
    private let words = NSSearchField()
    private var popUps: [(button: NSPopUpButton, choices: () -> [ListChoice])] = []
    private let clear = NSButton(title: "", target: nil, action: nil)
    private let grouping = NSPopUpButton(frame: .zero, pullsDown: false)
    private var row = NSStackView()
    private var waiting: Task<Void, Never>?
    private(set) lazy var rowInsets: RowInsets = RowInsets(of: self, margin: Spacing.wide) { [weak self] in
        guard let self else { return }
        row.edgeInsets.left = rowInsets.left
        row.edgeInsets.right = rowInsets.right
    }

    /// The field's width.
    static let wordsWidth: CGFloat = 200

    /// `page`'s bar.
    convenience init(model: AppModel, page: Page) {
        self.init(Self.parts(of: page, model: model))
    }

    init(_ parts: Parts) {
        self.parts = parts
        super.init(frame: .zero)
        words.placeholderString = "Filter"
        words.controlSize = .small
        words.font = .text(.detail)
        words.sendsSearchStringImmediately = true
        words.sendsWholeSearchString = false
        words.delegate = self
        words.target = self
        words.action = #selector(wordsChanged)
        words.widthAnchor.constraint(equalToConstant: Self.wordsWidth).isActive = true
        popUps = parts.popUps.map { popUp in
            let button = NSPopUpButton(frame: .zero, pullsDown: false)
            Self.style(button, name: popUp.name)
            button.menu?.delegate = self
            return (button, popUp.choices)
        }
        clear.title = parts.clearTitle
        clear.controlSize = .small
        clear.font = .text(.detail)
        clear.bezelStyle = .accessoryBarAction
        clear.target = self
        clear.action = #selector(clearFilters)
        Self.style(grouping, name: "Group By")
        grouping.toolTip = "How the list is grouped"
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let views =
            [words] + popUps.map(\.button) + [clear, gap] + (parts.groupings == nil ? [] : [grouping])
        row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = Spacing.small
        row.edgeInsets = NSEdgeInsets(top: Spacing.small, left: Spacing.wide, bottom: Spacing.small, right: Spacing.wide)
        // The pop-ups give way as the bar narrows, the last first: the row can be narrower than
        // everything in it, below the priority a window is resized at, and then leaves out the
        // views with the lowest visibility priority.
        row.setClippingResistancePriority(.defaultLow, for: .horizontal)
        for (index, popUp) in popUps.enumerated() {
            row.setVisibilityPriority(.init(Float(100 * (index + 1))), for: popUp.button)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        show()
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    isolated deinit {
        waiting?.cancel()
    }

    override func layout() {
        super.layout()
        rowInsets.updateSoon()
    }

    private static func style(_ button: NSPopUpButton, name: String) {
        button.controlSize = .small
        button.font = .text(.detail)
        button.setAccessibilityLabel(name)
    }

    /// The bar for `page`: the filters of the lists still to plan on the Inbox, Tasks and Someday,
    /// and otherwise the page's words, with how the Trash is grouped, and on the Journal a pause
    /// in typing before its words narrow every day.
    static func parts(of page: Page, model: AppModel) -> Parts {
        guard page.isFiltered else {
            return Parts(
                words: { model.listWords[page] ?? "" },
                setWords: { words in if (model.listWords[page] ?? "") != words { model.listWords[page] = words.isEmpty ? nil : words } },
                pause: page == .journal ? .milliseconds(300) : nil, isNarrowed: { !(model.listWords[page] ?? "").isEmpty },
                clearTitle: "Clear Filter", clear: { model.listWords[page] = nil },
                groupings: page == .trash ? { ListChoices.groupings(of: page, model) } : nil)
        }
        return Parts(
            words: { model.actionsFilter.words },
            setWords: { words in if model.actionsFilter.words != words { model.actionsFilter.words = words } },
            popUps: [
                .init(name: "Context") { ListChoices.contexts(model) }, .init(name: "Time Available") { ListChoices.times(model) },
                .init(name: "Energy") { ListChoices.energies(model) }, .init(name: "Due Date") { ListChoices.dueDates(model) },
            ],
            isNarrowed: { !model.actionsFilter.isEmpty }, clearTitle: "Clear Filters", clear: { model.actionsFilter = ActionsFilter() },
            groupings: { ListChoices.groupings(of: page, model) })
    }

    /// Shows the filters as they are now.
    func show() {
        let shown = parts.words()
        if waiting == nil, words.stringValue != shown { words.stringValue = shown }
        for popUp in popUps { fill(popUp.button, with: popUp.choices()) }
        clear.isHidden = !parts.isNarrowed()
        if let groupings = parts.groupings { fill(grouping, with: groupings()) }
    }

    /// Fills a pop-up's menu again as it opens, with the choices there are now.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let popUp = popUps.first(where: { $0.button.menu === menu }) else { return }
        fill(popUp.button, with: popUp.choices())
    }

    /// Gives `button` the choices, with a line before each that starts a group, and the chosen one
    /// selected.
    private func fill(_ button: NSPopUpButton, with choices: [ListChoice]) {
        guard let menu = button.menu else { return }
        menu.removeAllItems()
        var chosen: NSMenuItem?
        for choice in choices {
            if choice.startsGroup { menu.addItem(.separator()) }
            let item = NSMenuItem.closure(choice.name, action: choice.choose)
            item.image = choice.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            menu.addItem(item)
            if choice.isChosen() { chosen = item }
        }
        if let chosen { button.select(chosen) }
    }

    /// Narrows the list to what's typed: at once, or once typing has paused when the bar has a
    /// pause; clearing the field narrows it at once.
    @objc private func wordsChanged() {
        waiting?.cancel()
        waiting = nil
        let typed = words.stringValue
        guard let pause = parts.pause, !typed.isEmpty else {
            parts.setWords(typed)
            return
        }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self else { return }
            waiting = nil
            parts.setWords(typed)
        }
    }

    @objc private func clearFilters() {
        waiting?.cancel()
        waiting = nil
        parts.clear()
    }
}

extension EmptyPage {
    /// A list the filters leave empty, with Clear Filters.
    static func filtered(_ model: AppModel) -> EmptyPage {
        EmptyPage(
            .filtered, on: model.today, symbol: "line.3.horizontal.decrease.circle",
            button: ("Clear Filters", { model.actionsFilter = ActionsFilter() }))
    }

    /// A list its filter field leaves empty, with Clear Filter.
    static func filtered(_ model: AppModel, words page: Page) -> EmptyPage {
        EmptyPage(.filtered, on: model.today, symbol: "line.3.horizontal.decrease.circle", button: ("Clear Filter", { model.listWords[page] = nil }))
    }
}
