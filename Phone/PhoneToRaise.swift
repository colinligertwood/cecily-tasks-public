import SwiftData
import SwiftUI
import TasksCore

/// A meeting's To Raise list, shown when there's something in it. A row's circle marks its item
/// done, as in any list, and the speech bubble at its end, filled with a tick once it's raised,
/// marks it raised at this meeting alone; a done item has no bubble. Tapping the row opens its
/// item. A step that waits its turn is lighter.
struct PhoneToRaise: View {
    let meeting: Item
    @Environment(\.modelContext) private var context
    @Environment(TasksDay.self) private var day
    @Environment(PhoneUndo.self) private var undo
    @Environment(PhoneViewChoices.self) private var choices
    @Query private var raisings: [Raising]

    init(meeting: Item) {
        self.meeting = meeting
        let id = meeting.id
        _raisings = Query(filter: #Predicate<Raising> { $0.meeting?.id == id })
    }

    var body: some View {
        let rows = ToRaise.rows(raisings, today: day.today, doneSince: choices.doneSince(in: day))
        if !rows.isEmpty {
            Section("To Raise") {
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Button(row.item.isDone ? "Not Done" : "Done", systemImage: row.item.isDone ? "checkmark.circle.fill" : "circle") {
                            undo.toggleDone([row.item], today: day.today, in: context)
                        }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.borderless)
                        .disabled(!row.item.takesDone)
                        NavigationLink {
                            PhoneItemView(id: row.item.id)
                        } label: {
                            PhoneRow(item: row.item, isRaised: row.isRaised, isDimmed: row.isDimmed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if !row.item.isDone {
                            Button(
                                row.isRaised ? "Mark as Not Raised" : "Mark as Raised",
                                systemImage: row.isRaised ? "checkmark.bubble.fill" : "text.bubble"
                            ) { toggleRaised(row) }
                            .labelStyle(.iconOnly)
                            .font(.title3)
                            .foregroundStyle(row.isRaised ? .secondary : .tertiary)
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
    }

    private func toggleRaised(_ row: ToRaiseRow) {
        let step = Raisings.toggleRaised(row.item, at: meeting, in: context)
        try? context.save()
        undo.record([step], named: "Mark as Raised", saying: row.isRaised ? nil : "Raised", in: context)
    }
}
