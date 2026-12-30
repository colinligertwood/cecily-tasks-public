import AppKit
import Testing

@testable import CecilyTasks

/// Notes' Markdown drawn as attributed text.
@MainActor
struct NotesTextTests {
    func text(_ markdown: String) -> NSAttributedString {
        NotesText.attributed(markdown, size: 13, color: .labelColor, secondary: .secondaryLabelColor)
    }

    func font(_ text: NSAttributedString, at substring: String) -> NSFont? {
        let range = (text.string as NSString).range(of: substring)
        return text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
    }

    @Test func headingsAreSemiboldAndTheFirstTwoALittleLarger() {
        let text = text("# One\n\n## Two\n\n### Three\n\nBody")
        #expect(font(text, at: "One")?.pointSize == 13 * NotesStyle.heading1)
        #expect(font(text, at: "Two")?.pointSize == 13 * NotesStyle.heading2)
        #expect(font(text, at: "Three")?.pointSize == 13)
        #expect(font(text, at: "Body")?.fontDescriptor.symbolicTraits.contains(.bold) == false)
        #expect(text.string == "One\nTwo\nThree\nBody")
    }

    @Test func taskBoxesBulletsAndNumbersStartTheirLines() {
        #expect(text("- [ ] Call Sam\n- [x] Book the room").string == "☐\tCall Sam\n☑\tBook the room")
        #expect(text("- Milk\n- Eggs").string == "•\tMilk\n•\tEggs")
        #expect(text("3. Three\n4. Four").string == "3.\tThree\n4.\tFour")
    }

    @Test func linesAreKeptAsTyped() {
        #expect(text("one\ntwo").string == "one\u{2028}two")
    }

    @Test func linksStruckTextAndNoPictures() {
        let text = text("See [Sam](cecily-tasks://item/1) and ~~gone~~ ![a picture](https://example.com/a.png)")
        let link = (text.string as NSString).range(of: "Sam")
        #expect(text.attribute(.link, at: link.location, effectiveRange: nil) as? URL == URL(string: "cecily-tasks://item/1"))
        let gone = (text.string as NSString).range(of: "gone")
        #expect(text.attribute(.strikethroughStyle, at: gone.location, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(!text.string.contains("picture"))
    }
}
