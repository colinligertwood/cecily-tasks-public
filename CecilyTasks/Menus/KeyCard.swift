import CecilyKit
import SwiftUI

/// The keyboard shortcuts, in a sheet: the jobs side by side in columns (`jobs`), each under a
/// heading of the job and the keys it holds, with a line under it, each row the key tapped and what
/// it does, every column as wide as the widest; then what the modifier keys' symbols stand for. The
/// Mac's standard keys aren't listed. Every line is one line, and the sheet is as big as the card.
struct KeyCard: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        card
            .fixedSize()
            .onExitCommand { dismiss() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            Text("Keyboard Shortcuts")
                .font(.text(.heading))
            HStack(alignment: .top, spacing: Spacing.wide) {
                ForEach(Self.jobs) { job in
                    column(job)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                ForEach(KeyCommand.legend, id: \.symbol) { key in
                    Text("\(key.symbol) \(key.name)")
                }
                Spacer(minLength: Spacing.wide)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("sheet.save")
            }
            .font(.text(.detail))
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(Spacing.wide)
    }

    /// The jobs, left to right.
    static let jobs: [KeyCommand.Job] = [.navigate, .organize, .details, .view]

    /// The widest column's own width, which every column takes.
    @State private var columnWidth: CGFloat = 0

    private func column(_ job: KeyCommand.Job) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            heading(job)
            Divider()
            rows(KeyCommand.onCard.filter { $0.job == job })
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    columnWidth = max(columnWidth, $0)
                }
                .frame(width: columnWidth > 0 ? columnWidth : nil, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// The job, and the keys it holds.
    private func heading(_ job: KeyCommand.Job) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(job.rawValue)
                .font(.text(.section))
            if let held = job.held {
                HStack(spacing: Spacing.small) {
                    Text("Hold")
                    KeyCaps(caps: KeyCommand.caps(held))
                }
            }
        }
        .foregroundStyle(.secondary)
    }

    /// Each command's key tapped and what it does, with a gap between groups.
    private func rows(_ commands: [KeyCommand]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            ForEach(Array(commands.enumerated()), id: \.element.id) { index, command in
                if index > 0, commands[index - 1].group != command.group {
                    GridRow { Color.clear.frame(width: 1, height: 4).gridCellColumns(2) }
                }
                GridRow {
                    KeyCaps(caps: command.tapped)
                    Text(command.name)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(command.spoken)
            }
        }
    }
}

/// Keys, each in its own cap: at least as wide as it is tall, with its symbol centred. Dimmed, as
/// a hint beside something else, the cap is only outlined and its symbol lighter.
struct KeyCaps: View {
    let caps: [String]
    var isSmall = false
    var isDimmed = false

    var body: some View {
        HStack(spacing: isSmall ? 2 : 3) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                Text(cap)
                    .font(.text(isSmall ? .detail : .row))
                    .fontWeight(.medium)
                    .foregroundStyle(isDimmed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    .padding(.horizontal, cap.count > 1 ? (isSmall ? 3 : 5) : 0)
                    .frame(minWidth: isSmall ? 16 : 22, minHeight: isSmall ? 16 : 22)
                    .background(isDimmed ? AnyShapeStyle(.clear) : AnyShapeStyle(.fill.tertiary), in: RoundedRectangle(cornerRadius: isSmall ? 4 : 5))
                    .overlay(RoundedRectangle(cornerRadius: isSmall ? 4 : 5).strokeBorder(.separator))
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}
