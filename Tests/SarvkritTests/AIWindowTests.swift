import XCTest
@testable import Sarvkrit

final class AIWindowTests: XCTestCase {
    func testTheDefaultShortcutsAreControlOptionAAndQ() {
        XCTAssertEqual(AICustomPromptFeature.shortcut.defaultShortcut.displayString, "⌃⌥A")
        XCTAssertEqual(AIQuickQuestionFeature.shortcut.defaultShortcut.displayString, "⌃⌥Q")
    }

    func testEveryAIShortcutIsDifferent() {
        let shortcuts = [AIPrompt.proofread.shortcut!,
                         AICustomPromptFeature.shortcut.defaultShortcut,
                         AIQuickQuestionFeature.shortcut.defaultShortcut,
                         QuickLinksStore.defaultSelectionShortcut]
        XCTAssertEqual(Set(shortcuts).count, shortcuts.count)
    }

    func testQuickQuestionAsksForShortDirectAnswers() {
        XCTAssertTrue(AIQuickQuestionFeature.systemPrompt.contains("briefly and directly"))
    }

    func testAnswersShowMarkdownAndKeepLineBreaks() {
        let attributed = AIAnswerView.attributed("Open **Displays**\nthen `Night Shift`")
        XCTAssertEqual(String(attributed.characters), "Open Displays\nthen Night Shift")
    }

    func testBrokenMarkdownStillShowsTheText() {
        XCTAssertEqual(String(AIAnswerView.attributed("a [b").characters), "a [b")
    }
}
