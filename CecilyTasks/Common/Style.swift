import CecilyKit
import SwiftUI
import TasksCore

/// The kinds of text in the Mac app, each in one of the system's text styles at its own size, so
/// text follows the person's settings and the same kind of text looks the same everywhere, in four
/// sizes: a page's title, a heading within a page, anything read as text (a section's heading and
/// a row's title), and anything said about something (details, counts, notes under a control,
/// small print, and the labels over a list's parts).
enum TextKind: CaseIterable {
    /// An open thing's name. Title 2, semibold.
    case title
    /// A sheet's or the inspector's heading. Title 3, semibold.
    case heading
    /// A section's or a box's heading. Headline.
    case section
    /// A row's title, a field's text. Body.
    case row
    /// A row's details, counts, notes under a control, small print. Subheadline.
    case detail
    /// A label over a part of a list, and a day's name among a stop's events: Subheadline,
    /// semibold.
    case label

    /// The system text style it's drawn in.
    var style: Font.TextStyle {
        switch self {
        case .title: .title2
        case .heading: .title3
        case .section: .headline
        case .row: .body
        case .detail, .label: .subheadline
        }
    }

    /// The same style in AppKit.
    var appKitStyle: NSFont.TextStyle {
        switch self {
        case .title: .title2
        case .heading: .title3
        case .section: .headline
        case .row: .body
        case .detail, .label: .subheadline
        }
    }

    /// Whether it's semibold, bolder than its style's own weight.
    var isSemibold: Bool { self == .title || self == .heading || self == .label }
}

extension NSFont {
    /// The font for `kind`'s text.
    static func text(_ kind: TextKind) -> NSFont {
        text(kind, weight: kind.isSemibold ? .semibold : nil)
    }

    /// The font for `kind`'s text at `weight`, or at its style's own weight when that's nil.
    static func text(_ kind: TextKind, weight: NSFont.Weight?) -> NSFont {
        let font = NSFont.preferredFont(forTextStyle: kind.appKitStyle)
        return weight.map { NSFont.systemFont(ofSize: font.pointSize, weight: $0) } ?? font
    }

    /// `kind`'s text with monospaced digits, so figures line up: dates, times and counts.
    static func figures(_ kind: TextKind = .detail) -> NSFont {
        let font = text(kind)
        return .monospacedDigitSystemFont(ofSize: font.pointSize, weight: kind.isSemibold ? .semibold : .regular)
    }
}

extension Font {
    /// The font for `kind`'s text.
    static func text(_ kind: TextKind) -> Font {
        let font = Font.system(kind.style)
        return kind.isSemibold ? font.weight(.semibold) : font
    }

    /// The font for `kind`'s text at `scale` times its size, as notes are drawn when they're
    /// zoomed.
    static func text(_ kind: TextKind, scale: CGFloat) -> Font {
        guard scale != 1 else { return text(kind) }
        let font = NSFont.text(kind)
        return Font((NSFont(descriptor: font.fontDescriptor, size: font.pointSize * scale) ?? font) as CTFont)
    }
}

/// The app's spacing, from one scale, so the same kind of gap is the same everywhere.
/// The app's own sizes, beside CecilyKit's spacing scale.
extension Spacing {
    /// The side of the brand's rust square under an empty list's line.
    static let rustSquare: CGFloat = 6
    /// The smallest an item's, an event's or a journal entry's window is.
    static let leastOpenWindow = NSSize(width: minimumListWidth, height: 360)
    /// The narrowest and widest an open item's inspector is.
    static let inspectorWidths: ClosedRange<CGFloat> = 300...520
    /// The narrowest and widest the main window's calendar is.
    static let calendarWidths: ClosedRange<CGFloat> = 320...420
    /// The width of a title being edited in a popover on its row.
    static let titleEditorWidth: CGFloat = 320
    /// The smallest a list filled in by hand is in Settings.
    static let fillInList = NSSize(width: 420, height: 260)
    /// The height of an open item's lists, as a share of the window's: a third, up to 240 points.
    static func openListHeight(in height: CGFloat) -> CGFloat { min(height / 3, 240) }
    /// The narrowest a list or an open item can be: room for a row's circle, a short title and a
    /// few tags.
    static let minimumListWidth: CGFloat = 320
}

/// A label whose symbol takes the same width whatever symbol it is, centred in it, so the names
/// of a column of details start at the same place.
struct DetailLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.small) {
            configuration.icon
                .frame(width: symbolWidth)
            configuration.title
        }
    }
}

/// An item or event in its window on the Mac, filling it within the margins. A click on its
/// background takes the cursor out of a field, saving it, and clears the subtask selected.
private struct OpenPage: ViewModifier {
    let opened: Opened
    @Environment(WindowState.self) private var path
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .padding(.vertical, Spacing.wide)
            .padding(.horizontal, Spacing.wide)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isFocused = true
                        path.openSubtasks = []
                    }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
    }
}

extension View {
    /// Lays it out as `opened`, open in its window.
    func openPage(_ opened: Opened) -> some View {
        modifier(OpenPage(opened: opened))
    }

}

/// A part's heading that folds what's under it: the chevron, then its name as a list's part is
/// headed (`TextKind.label`).
/// Without `showsChevron` the chevron's room is kept, so headings line up whether they fold or not.
/// The chevron sits beside the name rather than in a row with it, so the heading's baseline is the
/// name's, and text beside it lines up with the name. It's a point taller than the name, as tall
/// as the tallest detail tag beside it, so a row it heads is the same height whatever's beside it.
struct FoldHeading: View {
    let title: String
    let isFolded: Bool
    var showsChevron = true
    @ScaledMetric(relativeTo: .headline) private var minHeight: CGFloat = 17
    private static let chevronWidth = FoldChevron.width

    var body: some View {
        Text(title)
            .font(.text(.label))
            .padding(.leading, Self.chevronWidth + Spacing.small)
            .overlay(alignment: .leading) {
                FoldChevron(isFolded: isFolded)
                    .frame(width: Self.chevronWidth)
                    .opacity(showsChevron ? 1 : 0)
            }
            .frame(minHeight: minHeight, alignment: .topLeading)
    }
}

/// The heading of a part of an open item that folds (Subtasks, To Raise, a meeting's Tasks): its
/// chevron and name, which fold it when it has something to fold, how many it holds after them,
/// and its own buttons at its end.
struct FoldSectionHeader<Trailing: View>: View {
    let title: String
    @Binding var folded: Bool
    var canFold = true
    var count: (text: String, spoken: String)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Spacing.small) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { folded.toggle() }
            } label: {
                FoldHeading(title: title, isFolded: folded, showsChevron: canFold)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canFold)
            .accessibilityLabel(folded ? "Show \(title)" : "Fold \(title)")
            if let count { HeadingCount(text: count.text, spoken: count.spoken) }
            Spacer()
            trailing()
        }
        .padding(.vertical, Spacing.small)
    }
}

/// A list with nothing to show: a title saying what's missing, a sentence saying what goes
/// there or why it's empty, and an action where there's an obvious one.
struct EmptyList<Actions: View>: View {
    let title: String
    let symbol: String
    let description: String
    @ViewBuilder let actions: Actions
    /// Whether it's a list's, which has the brand's rust square under its line.
    private var isList = true

    init(_ title: String, symbol: String, description: String, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.symbol = symbol
        self.description = description
        self.actions = actions()
    }

    /// `screen`'s words for `day`.
    init(_ screen: EmptyScreen, on day: LocalDate, symbol: String, @ViewBuilder actions: () -> Actions) {
        let words = screen.words(on: day)
        self.init(words.title, symbol: symbol, description: words.line, actions: actions)
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            VStack(spacing: Spacing.medium) {
                Text(description)
                if isList {
                    Rectangle()
                        .fill(Color(nsColor: Tone.rust))
                        .frame(width: Spacing.rustSquare, height: Spacing.rustSquare)
                        .accessibilityHidden(true)
                }
            }
        } actions: {
            actions
        }
    }

    /// The same, for something that isn't a list, without the rust square.
    func notAList() -> Self {
        var copy = self
        copy.isList = false
        return copy
    }
}

extension EmptyList where Actions == EmptyView {
    init(_ title: String, symbol: String, description: String) {
        self.init(title, symbol: symbol, description: description) { EmptyView() }
    }

    /// `screen`'s words for `day`.
    init(_ screen: EmptyScreen, on day: LocalDate, symbol: String) {
        self.init(screen, on: day, symbol: symbol) { EmptyView() }
    }
}

/// What an open item shows when the item has gone.
struct ItemNotFound: View {
    var body: some View {
        EmptyList(.notFound, on: LocalDate(.now, in: .current), symbol: "questionmark.circle").notAList()
    }
}

extension View {
    /// Marks it as somewhere dragged rows can be dropped while they're over it: the accent colour,
    /// faintly filled behind it and outlined over it, in `shape`.
    func dropHighlight<S: InsettableShape>(_ isTargeted: Bool, in shape: S) -> some View {
        background {
            shape.fill(Color(nsColor: DropLook.fill)).opacity(isTargeted ? 1 : 0)
        }
        .overlay {
            shape.strokeBorder(Color(nsColor: DropLook.outline), lineWidth: DropLook.outlineWidth).opacity(isTargeted ? 1 : 0)
        }
    }
}

/// The chevron that folds and unfolds what's under something: pointing right when folded, down
/// when open.
struct FoldChevron: View {
    /// The width of the column a chevron is drawn in, before what it folds.
    static let width: CGFloat = 10
    let isFolded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: RowStyle.chevronSize))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isFolded ? 0 : 90))
    }
}
