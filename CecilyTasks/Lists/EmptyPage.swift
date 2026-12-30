import AppKit
import CecilyKit
import TasksCore

/// A page with nothing to show, as `EmptyPageView` draws it: a title saying what's missing, a
/// sentence saying what goes there or why it's empty, and a button where there's an obvious
/// thing to do.
struct EmptyPage {
    let title: String
    let symbol: String
    let line: String
    var button: (title: String, action: () -> Void)?

    init(_ title: String, symbol: String, line: String, button: (title: String, action: () -> Void)? = nil) {
        self.title = title
        self.symbol = symbol
        self.line = line
        self.button = button
    }

    /// `screen`'s words for `day`.
    init(_ screen: EmptyScreen, on day: LocalDate, symbol: String, button: (title: String, action: () -> Void)? = nil) {
        let words = screen.words(on: day)
        self.init(words.title, symbol: symbol, line: words.line, button: button)
    }
}

/// An `EmptyPage`, centred: its symbol, large and grey, its title, its line in grey under it, a
/// small square of the brand's rust, and its button. Clicks anywhere but the button go through to
/// what's under it.
final class EmptyPageView: NSView {
    private let symbol = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let line = NSTextField(wrappingLabelWithString: "")
    private let mark = RustMark()
    private let button = NSButton(title: "", target: nil, action: nil)
    private var action: () -> Void = {}

    private static let lineWidth: CGFloat = 320

    override init(frame: NSRect) {
        super.init(frame: frame)
        symbol.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 40, weight: .regular)
        symbol.contentTintColor = .secondaryLabelColor
        title.font = .text(.title)
        title.alignment = .center
        title.lineBreakMode = .byTruncatingTail
        line.font = .text(.row)
        line.textColor = .secondaryLabelColor
        line.alignment = .center
        line.preferredMaxLayoutWidth = Self.lineWidth
        button.bezelStyle = .push
        button.target = self
        button.action = #selector(pressed)
        let stack = NSStackView(views: [symbol, title, line, mark, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = Spacing.small
        stack.setCustomSpacing(Spacing.medium, after: symbol)
        stack.setCustomSpacing(Spacing.medium, after: line)
        stack.setCustomSpacing(Spacing.large, after: mark)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Spacing.wide),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Spacing.wide),
            line.widthAnchor.constraint(lessThanOrEqualToConstant: Self.lineWidth),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("Not used from a storyboard")
    }

    /// Wraps the line where the view is narrower than it.
    override func layout() {
        let room = min(Self.lineWidth, max(bounds.width - 2 * Spacing.wide, 0))
        if line.preferredMaxLayoutWidth != room { line.preferredMaxLayoutWidth = room }
        super.layout()
    }

    /// Shows `page`.
    func show(_ page: EmptyPage) {
        symbol.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
        title.stringValue = page.title
        line.stringValue = page.line
        if let shown = page.button {
            button.title = shown.title
            action = shown.action
            button.isHidden = false
        } else {
            action = {}
            button.isHidden = true
        }
    }

    @objc private func pressed() {
        action()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === button ? hit : nil
    }
}

/// The small square of the brand's rust under an empty page's line.
private final class RustMark: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: Spacing.rustSquare, height: Spacing.rustSquare) }

    override func draw(_ dirtyRect: NSRect) {
        Tone.rust.setFill()
        bounds.fill()
    }

    override func isAccessibilityElement() -> Bool { false }
}
