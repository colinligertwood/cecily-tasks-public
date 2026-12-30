import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// The weekly review's records.
    var reviews: [ReviewRecord] { (try? context.fetch(FetchDescriptor<ReviewRecord>())) ?? [] }

    /// Starts the weekly review, or goes back to the one open, at its next list.
    func startReview() {
        WeeklyReview.start(in: context)
        save()
        showNextReviewList()
    }

    /// Ticks `page` in the review and goes to the next list not ticked. Ticking the last finishes
    /// the review.
    func markReviewed(_ page: Page) {
        guard let list = page.reviewList else { return }
        WeeklyReview.tick(list, in: context)
        save()
        showNextReviewList()
    }

    /// Ticks `page` in the review, or takes its tick off. Ticking the list showing goes to the
    /// next list not ticked.
    func toggleReviewed(_ page: Page) {
        guard let list = page.reviewList else { return }
        if WeeklyReview.ticked(reviews).contains(list) {
            WeeklyReview.untick(list, in: context)
            save()
        } else if page == self.page {
            markReviewed(page)
        } else {
            WeeklyReview.tick(list, in: context)
            save()
        }
    }

    /// The review's list before the one showing; nil on the first, and away from the review's
    /// lists.
    var previousReviewPage: Page? {
        page.reviewList?.before.map { Page($0) }
    }

    /// The review's list after the one showing, or its first away from the review's lists; nil on
    /// the last.
    var nextReviewPage: Page? {
        guard let list = page.reviewList else { return ReviewList.allCases.first.map { Page($0) } }
        return list.after.map { Page($0) }
    }

    /// Finishes the review, with whatever lists are ticked.
    func finishReview() {
        WeeklyReview.finish(in: context)
        save()
    }

    /// Shows the review's next list not ticked, while a review is open.
    func showNextReviewList() {
        let reviews = reviews
        guard WeeklyReview.current(reviews) != nil, let next = WeeklyReview.next(reviews) else { return }
        show(Page(next))
    }

    /// Shows `page`, with nothing selected.
    func show(_ page: Page) {
        self.page = page
        selection = []
    }
}
