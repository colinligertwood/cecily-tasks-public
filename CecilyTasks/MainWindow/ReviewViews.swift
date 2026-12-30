import CecilyKit
import SwiftData
import SwiftUI
import TasksCore

/// A bar along the foot of the main window's list while a weekly review is open: Reviewed, which
/// ticks the list showing and goes to the next, that a review is under way, how many lists are
/// reviewed, and Previous and Next, which go through its lists.
struct ReviewBar: View {
    @Environment(AppModel.self) private var model
    @Query private var reviews: [ReviewRecord]

    var body: some View {
        let ticked = WeeklyReview.ticked(reviews)
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: Spacing.small) {
                Button("Mark as Reviewed") { model.markReviewed(model.page) }
                    .disabled(model.page.reviewList.map(ticked.contains) ?? true)
                    .accessibilityIdentifier("review.reviewed")
                Label("Weekly Review", systemImage: "checklist.checked")
                    .font(.text(.section))
                Text("\(ticked.count) of \(ReviewList.allCases.count)")
                    .font(.text(.detail))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer(minLength: Spacing.small)
                Button("Previous List") { if let page = model.previousReviewPage { model.go(to: page) } }
                    .disabled(model.previousReviewPage == nil)
                    .accessibilityIdentifier("review.previous")
                Button("Next List") { if let page = model.nextReviewPage { model.go(to: page) } }
                    .disabled(model.nextReviewPage == nil)
                    .accessibilityIdentifier("review.next")
            }
            .padding(.horizontal, Spacing.wide)
            .padding(.vertical, Spacing.small)
        }
        .background(.bar)
    }
}

/// The weekly review at the foot of the Mac's sidebar, one row: while a review is open, how many
/// lists are reviewed ("3 of 5"), which goes to the next list, with Finish Review in its menu;
/// otherwise where it stands (`ReviewStatus`): the next review day, the row in grey, until it
/// comes; "Due today" on it; and how long it's been once one is missed. Then it starts a review.
struct ReviewFoot: View {
    /// How many lists are reviewed, while a review is open.
    let ticked: Int?
    let status: ReviewStatus
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            if ticked == nil { model.startReview() } else { model.showNextReviewList() }
        } label: {
            HStack(spacing: Spacing.small) {
                Label("Review", systemImage: ticked == nil ? "checklist.unchecked" : "checklist.checked")
                    .font(.text(.row))
                Spacer(minLength: Spacing.tight)
                Text(words)
                    .font(.text(.detail))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(isAhead ? .secondary : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if ticked == nil {
                Button("Start Review") { model.startReview() }
            } else {
                Button("Finish Review") { model.finishReview() }
            }
        }
        .help("Weekly review: \(spoken)")
        .accessibilityLabel("Weekly review, \(spoken)")
        .accessibilityHint(ticked == nil ? "Starts the weekly review" : "Goes to the next list to review")
    }

    /// Whether no review is open and none is due yet.
    private var isAhead: Bool {
        guard ticked == nil, case .due = status else { return false }
        return true
    }

    /// "3 of 5", the next review day's name, "Due today", or "None for 3 weeks".
    private var words: String {
        if let ticked { return "\(ticked) of \(ReviewList.allCases.count)" }
        return switch status {
        case .open: ""
        case .due(let day): day.date(in: .current, hour: 12).formatted(.dateTime.weekday(.wide))
        case .dueToday: "Due today"
        case .missed(let weeks): "None for \(weeks) weeks"
        }
    }

    /// The same, as a phrase: "3 of 5 lists reviewed", "due Friday", "due today", "none for 3 weeks".
    private var spoken: String {
        if let ticked { return "\(ticked) of \(ReviewList.allCases.count) lists reviewed" }
        return switch status {
        case .open: "open"
        case .due: "due \(words)"
        case .dueToday: "due today"
        case .missed(let weeks): "none for \(weeks) weeks"
        }
    }
}
