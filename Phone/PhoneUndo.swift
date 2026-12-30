import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Undo on iPhone: each change is a step of the window's undo manager, which the system's shake and
/// three-finger swipe undo, and one made with a swipe or a choice says what it did in a bar with
/// Undo, for a few seconds. The bar goes as soon as anything is undone or redone, however it is.
@MainActor
@Observable
final class PhoneUndo {
    /// What the bar says, while it shows.
    private(set) var message: String?
    @ObservationIgnored var undoManager: UndoManager? {
        didSet {
            guard undoManager !== oldValue else { return }
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange].map { name in
                NotificationCenter.default.addObserver(forName: name, object: undoManager, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.hide() }
                }
            }
        }
    }
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Registers the decisions, made and saved in `context`, as one step named `name`, saying
    /// `message` in the bar when there is one.
    func record(_ undos: [Clarifier.Undo?], named name: String, saying message: String? = nil, in context: ModelContext) {
        let undos = undos.compactMap(\.self)
        guard let undoManager, !undos.isEmpty else { return }
        UndoSteps.register(undos, named: name, in: context, with: undoManager) { try? context.save() }
        show(message)
    }

    /// Registers `undo` as a step named `name`, for a change that keeps no record of how things
    /// were, saying `message` in the bar when there is one.
    func record(named name: String, saying message: String? = nil, undo: @escaping @MainActor () -> Void) {
        guard let undoManager else { return }
        UndoSteps.register(named: name, with: undoManager, undo: undo)
        show(message)
    }

    /// Makes a change to items with one of their setters, saves it in `context`, and registers it
    /// as one step named `name`. Items the change leaves as they were aren't part of it.
    func edit(_ items: [Item], named name: String, saying message: String? = nil, in context: ModelContext, _ change: (Item) -> Void) {
        let steps = items.map { ($0, $0.modifiedAt, Clarifier.Undo([$0], title: $0.title)) }
        items.forEach(change)
        try? context.save()
        record(steps.filter { $0.0.modifiedAt != $0.1 }.map(\.2), named: name, saying: message, in: context)
    }

    /// Marks the items done, or open again when they all are, saves it in `context`, and registers
    /// it as a step, saying so in the bar.
    func toggleDone(_ items: [Item], today: LocalDate, in context: ModelContext) {
        let (reopened, step) = Clarifier.toggleDone(items, today: today, in: context)
        try? context.save()
        if let step {
            record([step], named: "Mark as Done", saying: "Marked done", in: context)
        } else if reopened {
            record(named: "Mark as Not Done", saying: "Marked not done") { [weak self] in
                self?.toggleDone(items, today: today, in: context)
            }
        }
    }

    /// Schedules `item` for today, with whatever else puts it on Today as something to do
    /// (`MoveSteps`), such as filing it in Tasks or opening it again, with the defaults Settings
    /// gives for the details Tasks requires that it lacks, saves it in `context`, and registers it
    /// as one step, saying so in the bar.
    func scheduleForToday(_ item: Item, today: LocalDate, in context: ModelContext) {
        guard var steps = MoveSteps.steps(for: item, to: .today, today: today, doneSince: nil), !steps.isEmpty else { return }
        let name = "Schedule for Today"
        UndoSteps.grouping(named: name, with: undoManager) {
            if steps.first == .reopen, item.takesDone {
                toggleDone([item], today: today, in: context)
                steps.removeFirst()
            }
            let filled = RequiredDetails.current(in: context).fillDefaults([item], into: .action)
            let undos = MoveSteps.make(steps, to: item, today: today).undos
            try? context.save()
            record(filled + undos, named: name, saying: "Scheduled for today", in: context)
        }
    }

    /// Undoes the last step, from the bar.
    func undo() {
        undoManager?.undo()
        hide()
    }

    /// Says `message` in the bar for five seconds, unless it's nil or a step is being undone or
    /// redone.
    func show(_ message: String?) {
        if let undoManager, undoManager.isUndoing || undoManager.isRedoing { return }
        hiding?.cancel()
        self.message = message
        guard message != nil else { return }
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        hiding?.cancel()
        withAnimation { message = nil }
    }
}

/// The bar at the foot of a screen that says what was just done, with Undo.
private struct PhoneUndoBar: ViewModifier {
    @Environment(PhoneUndo.self) private var undo

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message = undo.message {
                HStack(spacing: 16) {
                    Text(message).font(.role(.detail))
                    Button("Undo") { undo.undo() }
                        .font(.role(.detail))
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: undo.message)
    }
}

extension View {
    /// The bar that says what was just done, with Undo.
    func undoBar() -> some View {
        modifier(PhoneUndoBar())
    }
}

extension ClarifyOutcome.Destination {
    /// What filing an item here did, for the undo bar: "Moved to Trash", "Filed in Someday".
    var doneMessage: String {
        switch self {
        case .trash: "Moved to Trash"
        case .someday: "Filed in Someday"
        case .reference: "Filed in Notes"
        case .doneNow: "Marked done"
        case .waiting: "Filed in Waiting"
        case .scheduled: "Scheduled for today"
        case .action: "Filed in Tasks"
        }
    }
}
