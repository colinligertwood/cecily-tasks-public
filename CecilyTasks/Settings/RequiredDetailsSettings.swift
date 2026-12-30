import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// The details that can be required, each with a tickbox that makes it required and its default
/// for new items beside it, kept in the synced settings record.
struct RequiredDetailsSettings: View {
    @Environment(AppModel.self) private var model
    @Query private var settings: [AppSettings]
    @State private var choosing: ItemField?

    var body: some View {
        Section {
            if let record = settings.first {
                let details = RequiredDetails(record)
                ForEach(RequiredDetails.fields, id: \.self) { field in
                    HStack(spacing: Spacing.small) {
                        Toggle(field.placeholder, isOn: required(field, details, record))
                            .toggleStyle(.checkbox)
                        Spacer(minLength: Spacing.tight)
                        DetailValueButton(field: field, values: details.defaults, isChoosing: choosing(field)) { values in
                            var changed = details
                            changed.defaults = values
                            save(changed, to: record)
                        }
                    }
                }
            }
        } header: {
            Text("Required Details")
        } footer: {
            Text(
                "A new item starts with the default beside each detail. One that's ticked is asked for when an item goes into Tasks, Waiting, or Someday without it, and Area when a note goes into Notes; the Inbox needs none."
            )
        }
    }

    private func required(_ field: ItemField, _ details: RequiredDetails, _ record: AppSettings) -> Binding<Bool> {
        Binding {
            details.required.contains(field)
        } set: { isOn in
            var changed = details
            if isOn { changed.required.insert(field) } else { changed.required.remove(field) }
            save(changed, to: record)
        }
    }

    private func choosing(_ field: ItemField) -> Binding<Bool> {
        Binding(get: { choosing == field }, set: { choosing = $0 ? field : nil })
    }

    private func save(_ details: RequiredDetails, to record: AppSettings) {
        let before = record.modifiedAt
        details.write(to: record)
        if record.modifiedAt != before { model.save() }
    }
}

/// A detail's value in `values` as the inspector's button shows it, "None" when it has none, which
/// opens its choices in a menu under it; choosing one gives `values` changed to `change`.
struct DetailValueButton: View {
    let field: ItemField
    let values: DetailValues
    @Binding var isChoosing: Bool
    let change: (DetailValues) -> Void
    @Environment(AppModel.self) private var model

    init(field: ItemField, values: DetailValues, isChoosing: Binding<Bool>, change: @escaping (DetailValues) -> Void) {
        self.field = field
        self.values = values
        self._isChoosing = isChoosing
        self.change = change
    }

    var body: some View {
        ValueButton(values.describe(field, in: model.context).map(DetailValue.value) ?? .none) { isChoosing = true }
            .choiceMenu(isPresented: $isChoosing) {
                let options = values.options(for: field, in: model.context)
                guard !options.isEmpty else { return Choices([Choices.Choice(Self.noneName(field), isOn: false) {}]) }
                return Choices(
                    options.map { option in
                        Choices.Choice(option.name, isOn: option.isOn) {
                            var changed = values
                            option.change(&changed)
                            change(changed)
                        }
                    })
            }
    }

    /// What the menu says when there's nothing to choose from.
    private static func noneName(_ field: ItemField) -> String {
        field == .promisedTo ? "No People Yet" : "None to Choose"
    }
}
