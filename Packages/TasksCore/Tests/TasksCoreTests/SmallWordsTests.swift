import Foundation
import Testing

@testable import TasksCore

/// How long an action has gone unchanged, the filters' summary, and which parts are folded.
struct SmallWordsTests {
    @Test(arguments: [(14, "2 weeks"), (62, "8 weeks"), (63, "2 months"), (95, "3 months")])
    func unchangedAge(days: Int, words: String) {
        #expect(ActionsList.unchangedAge(days: days) == words)
    }

    @Test func theFiltersInAFewWords() {
        var filter = ActionsFilter()
        #expect(filter.summary(context: nil) == "")
        filter.words = " boiler "
        filter.energy = .low
        filter.dueSoon = true
        #expect(filter.summary(context: "Calls") == "“boiler” · Calls · low energy · due within a week")
    }

    @Test func foldingAPartKeepsTheOthers() {
        let a = UUID()
        let b = UUID()
        let folded = FoldedParts.setting(a, folded: true, in: "")
        #expect(folded == a.uuidString)
        let both = FoldedParts.setting(b, folded: true, in: folded)
        #expect(both == "\(a.uuidString) \(b.uuidString)")
        #expect(FoldedParts.setting(a, folded: false, in: both) == b.uuidString)
        #expect(FoldedParts.setting(a, folded: true, in: both) == "\(b.uuidString) \(a.uuidString)")
    }
}
