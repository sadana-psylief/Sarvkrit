import XCTest
@testable import Sarvkrit

final class AIPromptTests: XCTestCase {
    func testProofreadShipsOnControlOptionP() {
        XCTAssertEqual(AIPrompt.proofread.name, "Proofread")
        XCTAssertEqual(AIPrompt.proofread.shortcut?.displayString, "⌃⌥P")
        XCTAssertTrue(AIPrompt.proofread.instruction.contains("grammar"))
    }

    func testTheSystemPromptCarriesTheInstructionAndAsksForTextOnly() {
        let system = AIPromptText.systemPrompt(for: "Make it formal.")
        XCTAssertTrue(system.contains("Make it formal."))
        XCTAssertTrue(system.contains("only the resulting text"))
    }

    func testTheSelectionsOwnSpacesAndLineBreaksAreKept() {
        XCTAssertEqual(AIPromptText.keepingEdges(of: "  teh cat\n", around: "The cat."), "  The cat.\n")
        XCTAssertEqual(AIPromptText.keepingEdges(of: "teh cat", around: "\nThe cat.\n"), "The cat.")
        XCTAssertEqual(AIPromptText.keepingEdges(of: "   ", around: "x"), "x")
    }

    func testQuotesAndCodeFencesAroundTheAnswerAreRemoved() {
        XCTAssertEqual(AIPromptText.unwrap("\"The cat.\"", original: "teh cat"), "The cat.")
        XCTAssertEqual(AIPromptText.unwrap("“The cat.”", original: "teh cat"), "The cat.")
        XCTAssertEqual(AIPromptText.unwrap("```\nThe cat.\n```", original: "teh cat"), "The cat.")
    }

    func testQuotesTheSelectionHadAreKept() {
        XCTAssertEqual(AIPromptText.unwrap("\"Hi there.\"", original: "\"hi there\""), "\"Hi there.\"")
    }

    func testProofreadIsThereUntilRemovedAndChangesAreKept() {
        let defaults = UserDefaults(suiteName: "ai-prompts-\(UUID().uuidString)")!
        XCTAssertEqual(AIPromptStore(defaults: defaults).prompts, [.proofread])

        let formal = AIPrompt(name: "Formal", instruction: "Make it formal.", shortcut: nil)
        AIPromptStore(defaults: defaults).prompts = [formal]
        XCTAssertEqual(AIPromptStore(defaults: defaults).prompts, [formal])

        AIPromptStore(defaults: defaults).prompts = []
        XCTAssertEqual(AIPromptStore(defaults: defaults).prompts, [], "removing Proofread sticks")
    }

    func testReadyMadePromptsHaveNamesAndNoShortcuts() {
        XCTAssertGreaterThanOrEqual(AIPrompt.readyMade.count, 5)
        for prompt in AIPrompt.readyMade {
            XCTAssertFalse(prompt.name.isEmpty)
            XCTAssertFalse(prompt.instruction.isEmpty)
            XCTAssertNil(prompt.shortcut, prompt.name)
        }
        XCTAssertEqual(Set(AIPrompt.readyMade.map(\.name)).count, AIPrompt.readyMade.count)
    }

    func testAddingAReadyMadePromptTwiceGivesTwoPrompts() {
        let example = AIPrompt.readyMade[0]
        let first = example.copyToAdd(), second = example.copyToAdd()
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first.id, example.id)
        XCTAssertEqual(first.name, example.name)
        XCTAssertEqual(first.instruction, example.instruction)
    }

    func testAFencedSelectionKeepsItsFences() {
        let fenced = "```\nlet x = 1\n```"
        XCTAssertEqual(AIPromptText.unwrap(fenced, original: fenced), fenced)
        XCTAssertEqual(AIPromptText.unwrap("```\nHello\n```", original: "helo"), "Hello")
    }
}
