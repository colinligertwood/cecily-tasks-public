import CecilyKit
import SwiftUI
import TasksCore

/// A count beside a section's heading in an open item, such as how many subtasks aren't done, in
/// plain grey figures.
struct HeadingCount: View {
    let text: String
    let spoken: String

    var body: some View {
        Text(text)
            .font(.text(.detail))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(spoken)
    }
}

/// Something that failed, as a line of words in grey after the problem's red warning symbol.
struct ProblemNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label {
            Text(text).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.problem)
        }
        .font(.text(.detail))
    }
}
