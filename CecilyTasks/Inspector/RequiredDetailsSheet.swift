import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// Asks for the details a list requires that items moving into it lack, each starting at its
/// default from Settings, and who they're waiting for when the move asks; the move's button makes
/// it, giving each item the details it lacks, and Cancel leaves them where they were.
struct RequiredDetailsSheet: View {
    let ask: RequiredAsk
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(filter: WaitingList.waitingForSomeone) private var waiting: [Item]
    @State private var values = DetailValues()
    @State private var person = ""
    @State private var choosing: ItemField?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(ask.name)
                    .font(.text(.heading))
                Text(line)
                    .font(.text(.detail))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Grid(alignment: .leading, horizontalSpacing: Spacing.medium, verticalSpacing: Spacing.small) {
                ForEach(ask.fields, id: \.self) { field in
                    GridRow {
                        Label(field.placeholder, systemImage: field.symbol)
                        DetailValueButton(field: field, values: values, isChoosing: choosing(field)) { values = $0 }
                            .gridColumnAlignment(.leading)
                    }
                }
                if ask.asksWaitingFor {
                    GridRow {
                        Label(ItemField.waitingFor.placeholder, systemImage: ItemField.waitingFor.symbol)
                        TextField("Waiting for", text: $person)
                            .textFieldStyle(.roundedBorder)
                            .textInputSuggestions(WaitingList.matches(person, among: WaitingList.people(waiting)), id: \.self) {
                                Text($0).textInputCompletion($0)
                            }
                    }
                }
            }
            SheetButtons(title: ask.name, isDisabled: !isComplete, dont: { dismiss() }, confirm: confirm)
        }
        .padding(Spacing.wide)
        .frame(width: 360)
        .onAppear { values = startingValues }
    }

    /// What the sheet is for, under its title.
    private var line: String {
        let list = ask.bucket.listName
        if ask.items.count == 1, let item = ask.items.first {
            return "“\(item.displayTitle)” needs these to go in \(list)."
        }
        return "Items going in \(list) without these get what's chosen here."
    }

    /// The defaults from Settings for the details asked for, leaving out an area or context that's
    /// gone.
    private var startingValues: DetailValues {
        let defaults = RequiredDetails.current(in: model.context).defaults
        var values = DetailValues()
        for field in ask.fields {
            switch field {
            case .area: values.area = defaults.describe(.area, in: model.context) == nil ? nil : defaults.area
            case .promisedTo: values.promisedTo = defaults.promisedTo
            case .contexts:
                let ids = Set(((try? model.context.fetch(FetchDescriptor<Context>())) ?? []).map(\.id))
                values.contexts = defaults.contexts.filter(ids.contains)
            case .timeEstimate: values.timeEstimate = defaults.timeEstimate
            case .energy: values.energy = defaults.energy
            default: break
            }
        }
        return values
    }

    private var trimmedPerson: String { person.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether every detail asked for has a value, and who they're waiting for when it's asked.
    private var isComplete: Bool {
        ask.fields.allSatisfy(values.has) && (!ask.asksWaitingFor || !trimmedPerson.isEmpty)
    }

    private func choosing(_ field: ItemField) -> Binding<Bool> {
        Binding(get: { choosing == field }, set: { choosing = $0 ? field : nil })
    }

    private func confirm() {
        guard isComplete else { return }
        model.fill(ask, with: values, waitingFor: ask.asksWaitingFor ? trimmedPerson : nil)
        dismiss()
    }
}
