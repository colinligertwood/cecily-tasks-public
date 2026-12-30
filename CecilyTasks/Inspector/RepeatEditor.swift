import AppKit
import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// How items repeat: Never, or how often and on which days of the calendar, when it ends, and how
/// many days before its date each copy is hidden until, with the rule as a sentence and its next
/// five dates. When it closes, by Return, Escape, or clicking away, what's chosen is set on every
/// item, if anything was changed; Never stops them repeating. A change to items that repeat
/// already, on other days, is for all upcoming copies, or with This One, for these copies only.
struct RepeatEditor: View {
    let items: [Item]
    @Environment(AppModel.self) private var model
    private let dismiss = CloseEditor()
    @State private var choices: RepeatChoices
    /// Whether the items are to repeat, which Never turns off.
    @State private var repeats: Bool
    /// How many times it happens in all, kept while it has no end.
    @State private var endCount: Int
    /// How many days before its date each copy is hidden until, kept while hiding is off.
    @State private var hideDays: Int
    /// Whether a change to items that repeat already, on other days, moves only these copies.
    @State private var thisOneOnly = false
    /// Whether anything has been changed, to set when it closes.
    @State private var isChanged = false
    /// Whether it has the keyboard, which it takes as it opens, so Escape closes it.
    @FocusState private var hasKeyboard: Bool

    init(items: [Item], today: LocalDate) {
        self.items = items
        let single = items.count == 1 ? items[0] : nil
        let choices = RepeatChoices(rule: single?.repeatRule?.rule, anchor: single?.repeatBase ?? today)
        _choices = State(initialValue: choices)
        _repeats = State(initialValue: !items.isEmpty && items.allSatisfy { $0.repeatRule != nil })
        _endCount = State(initialValue: choices.times ?? 10)
        _hideDays = State(initialValue: choices.showDaysBefore > 0 ? choices.showDaysBefore : 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Grid(alignment: .leading, horizontalSpacing: Spacing.small, verticalSpacing: Spacing.small) {
                row("Repeats") {
                    Picker("Frequency", selection: frequency) {
                        Text("Never").tag(Recurrence.Frequency?.none)
                        Divider()
                        Text("Daily").tag(Recurrence.Frequency?.some(.daily))
                        Text("Weekly").tag(Recurrence.Frequency?.some(.weekly))
                        Text("Monthly").tag(Recurrence.Frequency?.some(.monthly))
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                row("Every", isOn: repeats && choices.frequency != .monthly) {
                    number($choices.interval, in: 1...99, then: unit(plural: choices.interval != 1))
                }
                row("On", isOn: repeats && choices.frequency == .weekly) { weekdays }
                row("In", isOn: isByMonth, labelAt: UnitPoint(x: 1, y: 0.25)) { months }
                row("On", isOn: isByMonth) {
                    Picker("On", selection: $choices.monthlyBy) {
                        Text("Dates").tag(RepeatChoices.MonthlyBy.days)
                        Text("Day of the Week").tag(RepeatChoices.MonthlyBy.position)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                row("", isOn: isByMonth && choices.monthlyBy == .days) { dates }
                row("The", isOn: isByMonth && choices.monthlyBy == .position) { position }
                GridRow {
                    Divider().gridCellColumns(3)
                }
                Group {
                    row("Ends After", switch: isEnding) {
                        number(endingTimes, in: 1...999, then: endCount == 1 ? "time" : "times") {
                            if let lastDate {
                                Text("last on")
                                    .lineLimit(1)
                                    .fixedSize()
                                DatePill(day: lastDate)
                            }
                        }
                    }
                    row("Hide Until", switch: isHiding) {
                        number(hidingDays, in: 1...60, then: hideDays == 1 ? "day before" : "days before")
                    }
                }
                .disabled(!repeats)
            }
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(repeats ? rule.summary : items.count == 1 ? "It doesn't repeat." : "They don't repeat.")
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                nextDates
            }
            .font(.text(.detail))
            .foregroundStyle(.secondary)
            if repeats, !changing.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Picker("Change", selection: $thisOneOnly) {
                        Text("All Upcoming").tag(false)
                        Text("This One").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Text(
                        thisOneOnly
                            ? "Only this copy moves to the new days; the ones after it repeat as before."
                            : "This copy and every one after it move to the new days."
                    )
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding()
        .frame(width: 460)
        .background {
            // Return closes the form, which sets what's chosen.
            Button("Close") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboard)
        .onAppear { hasKeyboard = true }
        .onExitCommand { dismiss() }
        .onChange(of: choices) { isChanged = true }
        .onChange(of: repeats) { isChanged = true }
        .onDisappear(perform: apply)
    }

    /// A row of the form: its label, at `anchor` in its cell, and what it sets, both dimmed and
    /// disabled while `isOn` is false.
    private func row(_ label: String, isOn: Bool = true, labelAt anchor: UnitPoint = .trailing, @ViewBuilder content: () -> some View)
        -> some View
    {
        GridRow {
            Text(label)
                .foregroundStyle(isOn ? .primary : .secondary)
                .gridColumnAlignment(.trailing)
                .gridCellAnchor(anchor)
            Color.clear
                .gridCellUnsizedAxes([.horizontal, .vertical])
            content()
                .disabled(!isOn)
                .foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A row turned on and off by a checkbox of its own, in the column between the labels and what
    /// they set.
    private func row(_ label: String, switch isOn: Binding<Bool>, @ViewBuilder content: () -> some View) -> some View {
        GridRow {
            Text(label)
                .gridColumnAlignment(.trailing)
            Toggle(label, isOn: isOn)
                .labelsHidden()
            content()
                .disabled(!isOn.wrappedValue)
                .foregroundStyle(isOn.wrappedValue ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var isByMonth: Bool { repeats && choices.frequency == .monthly }

    private var rule: RepeatRule { choices.rule }

    /// The items that repeat already, on other days than `rule`'s.
    private var changing: [Item] {
        items.filter { $0.repeatRule?.rule.map { $0.fallsDifferently(from: rule) } ?? false }
    }

    /// The rule as a sentence, and its next five dates for one item.
    private var upcoming: [LocalDate] {
        guard items.count == 1, let item = items.first else { return [] }
        if !changing.isEmpty, let first = rule.firstDate(onOrAfter: model.today) {
            return [first] + rule.upcoming(after: first, count: 4)
        }
        return rule.upcoming(after: item.repeatBase ?? model.today)
    }

    /// The next five dates, each in a pill, as many as fit; or why there are none to show.
    @ViewBuilder private var nextDates: some View {
        let dates = upcoming
        HStack(spacing: Spacing.small) {
            if !repeats {
                EmptyView()
            } else if items.count != 1 {
                Text("Each item repeats from its own date.")
            } else if dates.isEmpty {
                Text("It won't come round again.")
            } else {
                Text("Next")
                ViewThatFits(in: .horizontal) {
                    ForEach((1...dates.count).reversed(), id: \.self) { count in
                        HStack(spacing: Spacing.tight) {
                            ForEach(dates.prefix(count), id: \.self) { date in
                                DatePill(day: date)
                            }
                        }
                    }
                }
            }
        }
        .frame(minHeight: 22)
    }

    /// Sets what's chosen on every item, when something was changed: stops those that repeat when
    /// it's Never, or else changes the repeat of those that repeat on other days, and gives the
    /// rest the rule.
    private func apply() {
        guard isChanged else { return }
        guard repeats else {
            let repeating = items.filter { $0.repeatRule != nil }
            if !repeating.isEmpty { model.setRepeat(repeating, nil, text: "") }
            return
        }
        let changing = changing
        let rest = items.filter { item in !changing.contains { $0.id == item.id } }
        if !changing.isEmpty { model.changeRepeat(changing, to: rule, text: rule.summary, thisOneOnly: thisOneOnly) }
        if !rest.isEmpty { model.setRepeat(rest, rule, text: rule.summary) }
    }

    /// Repeats' choice: Never, or how often.
    private var frequency: Binding<Recurrence.Frequency?> {
        Binding(
            get: { repeats ? choices.frequency : nil },
            set: { frequency in
                repeats = frequency != nil
                if let frequency { choices.frequency = frequency }
            })
    }

    private var weekdays: some View {
        grid(RepeatChoices.weekOrder, columns: 7, of: \.weekdays) { day in
            (Calendar.current.veryShortWeekdaySymbols[day.rawValue - 1], Calendar.current.weekdaySymbols[day.rawValue - 1])
        }
    }

    private var months: some View {
        grid(Array(1...12), columns: 6, of: \.months) { month in
            (Calendar.current.shortMonthSymbols[month - 1], Calendar.current.monthSymbols[month - 1])
        }
    }

    private var dates: some View {
        grid(Array(1...31) + [-1], columns: 8, of: \.monthDays) { day in
            day == -1 ? ("Last", "Last day") : ("\(day)", "Day \(day)")
        }
    }

    /// Buttons for `values`, each on while it's in the choices at `path`, in equal columns.
    private func grid<Value: Hashable>(
        _ values: [Value], columns: Int, of path: WritableKeyPath<RepeatChoices, Set<Value>>, names: @escaping (Value) -> (String, String)
    ) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.tight), count: columns), spacing: Spacing.tight) {
            ForEach(values, id: \.self) { value in
                let (short, full) = names(value)
                Toggle(isOn: member(value, of: path)) {
                    Text(short).frame(maxWidth: .infinity)
                }
                .toggleStyle(.button)
                .accessibilityLabel(full)
            }
        }
    }

    private var position: some View {
        HStack {
            Picker("The", selection: $choices.position) {
                ForEach(RepeatChoices.positions, id: \.self) { position in
                    Text(positionName(position)).tag(position)
                }
            }
            .labelsHidden()
            .fixedSize()
            Picker("Day", selection: $choices.positionDay) {
                ForEach(RepeatChoices.PositionDay.all, id: \.self) { day in
                    Text(day.name).tag(day)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private var isHiding: Binding<Bool> {
        Binding(get: { choices.showDaysBefore > 0 }, set: { choices.showDaysBefore = $0 ? hideDays : 0 })
    }

    private var hidingDays: Binding<Int> {
        Binding(
            get: { hideDays },
            set: {
                hideDays = $0
                choices.showDaysBefore = $0
            })
    }

    private var isEnding: Binding<Bool> {
        Binding(get: { choices.times != nil }, set: { choices.times = $0 ? endCount : nil })
    }

    private var endingTimes: Binding<Int> {
        Binding(
            get: { endCount },
            set: {
                endCount = $0
                choices.times = $0
            })
    }

    /// The day the last time falls on, for one item.
    private var lastDate: LocalDate? {
        thisDate.flatMap { choices.lastDate(times: endCount, from: $0) }
    }

    /// A number to type, right-aligned in room for three digits, its stepper, and `text` after them.
    private func number(
        _ value: Binding<Int>, in range: ClosedRange<Int>, then text: String, @ViewBuilder more: () -> some View = { EmptyView() }
    ) -> some View {
        HStack(spacing: Spacing.small) {
            NumberField(value: value, range: range)
                .frame(width: 44)
            Stepper("", value: value, in: range)
                .labelsHidden()
            Text(text)
                .lineLimit(1)
            more()
        }
    }

    /// The date of this copy, for one item: the new rule's first date when it moves there, or its own.
    private var thisDate: LocalDate? {
        guard items.count == 1, let item = items.first else { return nil }
        if !changing.isEmpty { return rule.firstDate(onOrAfter: model.today) }
        return item.repeatBase ?? model.today
    }

    private func member<Value: Hashable>(_ value: Value, of path: WritableKeyPath<RepeatChoices, Set<Value>>) -> Binding<Bool> {
        Binding(
            get: { choices[keyPath: path].contains(value) },
            set: { isOn in
                if isOn { choices[keyPath: path].insert(value) } else { choices[keyPath: path].remove(value) }
            })
    }

    private func positionName(_ position: Int) -> String {
        position == -1 ? "Last" : ["First", "Second", "Third", "Fourth", "Fifth"][position - 1]
    }

    private func unit(plural: Bool) -> String {
        switch choices.frequency {
        case .daily: plural ? "days" : "day"
        case .weekly: plural ? "weeks" : "week"
        case .monthly: plural ? "months" : "month"
        case .yearly: plural ? "years" : "year"
        }
    }
}

/// A day in a pill, as the repeat form shows its dates.
private struct DatePill: View {
    let day: LocalDate

    var body: some View {
        Text(CaptureDraft.format(day))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.hairline)
            .background(.fill.tertiary, in: Capsule())
    }
}
