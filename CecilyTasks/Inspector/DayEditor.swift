import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A day typed in quick capture's words ("fri", "tomorrow", "+3d", "2026-11-15") or chosen in a
/// calendar, with Remove Date at the bottom left. The field has the cursor when it opens, and shows
/// the day the words mean. A day chosen in the calendar is set at once. A typed one is set on
/// Return, which closes it, or when it closes any other way; Return with nothing typed just closes
/// it. Words that aren't a day aren't set: Return leaves it open to put them right, and closing it
/// keeps the day there was.
struct DayEditor: View {
    let day: LocalDate?
    let set: (LocalDate?) -> Void
    @Environment(AppModel.self) private var model
    private let dismiss = CloseEditor()
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            TextField("fri, tomorrow, +3d", text: $typed)
                .textFieldStyle(.roundedBorder)
                .focused($isTyping)
                .onSubmit(submit)
            Text(meaning)
                .font(.text(.detail))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            DatePicker(
                "Day",
                selection: Binding(
                    get: { (day ?? model.today).date(in: .current) },
                    set: { chosen in
                        typed = ""
                        set(LocalDate(chosen, in: .current))
                    }),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            Button("Remove Date") {
                typed = ""
                set(nil)
                dismiss()
            }
            .disabled(day == nil)
        }
        .padding()
        .onAppear { isTyping = true }
        .onDisappear(perform: setTyped)
    }

    private var isEmpty: Bool { typed.trimmingCharacters(in: .whitespaces).isEmpty }

    private var typedDay: LocalDate? {
        CaptureParser.day(typed.trimmingCharacters(in: .whitespaces).lowercased(), today: model.today)
    }

    /// The day the words mean, or what can be typed.
    private var meaning: String {
        if isEmpty { return "Type a day, or choose one" }
        return typedDay.map(CaptureDraft.format) ?? "Not a day"
    }

    private func submit() {
        guard isEmpty || typedDay != nil else { return }
        setTyped()
        dismiss()
    }

    /// Sets the typed day, when the words are one.
    private func setTyped() {
        guard let typedDay else { return }
        typed = ""
        set(typedDay)
    }
}
