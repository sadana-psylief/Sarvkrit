import XCTest
@testable import Sarvkrit

final class QuickLinkDetectorTests: XCTestCase {
    private let linear = QuickLink(
        name: "Linear", pattern: "https://linear.app/acme/issue/{project}-{id}", defaultProject: "APP")
    private let github = QuickLink(
        name: "GitHub", pattern: "https://github.com/acme/{project}/issues/{id}",
        defaultProject: "webapp")
    private let jira = QuickLink(
        name: "Jira", pattern: "https://acme.atlassian.net/browse/{project}-{id}", defaultProject: "OPS")
    private var both: [QuickLink] { [linear, github] }

    private func urls(_ text: String, _ links: [QuickLink]) -> [String] {
        QuickLinkDetector.matches(in: text, links: links).map(\.url.absoluteString)
    }

    // MARK: Deducing the service

    func testAKeyInTheDefaultProjectGoesToLinear() {
        XCTAssertEqual(urls("APP-1234", both), ["https://linear.app/acme/issue/APP-1234"])
    }

    func testAHashReferenceGoesToGitHub() {
        XCTAssertEqual(urls("#512", both), ["https://github.com/acme/webapp/issues/512"])
    }

    func testARepoReferenceGoesToThatRepo() {
        XCTAssertEqual(urls("other-repo#42", both), ["https://github.com/acme/other-repo/issues/42"])
    }

    func testAKeyPicksTheServiceWhoseProjectItIs() {
        XCTAssertEqual(urls("OPS-7", [linear, jira]), ["https://acme.atlassian.net/browse/OPS-7"])
        XCTAssertEqual(urls("app-7", [linear, jira]), ["https://linear.app/acme/issue/APP-7"])
    }

    func testAKeyInAnUnknownProjectIsOfferedToEveryKeyService() {
        XCTAssertEqual(urls("ABC-12", [linear, jira]),
                       ["https://linear.app/acme/issue/ABC-12", "https://acme.atlassian.net/browse/ABC-12"])
    }

    func testALoneNumberIsOfferedToEveryService() {
        XCTAssertEqual(urls("1234", both),
                       ["https://linear.app/acme/issue/APP-1234",
                        "https://github.com/acme/webapp/issues/1234"])
    }

    func testAFullAddressOfAKnownSiteOpensAsItIs() {
        let pr = "https://github.com/acme/webapp/pull/512"
        XCTAssertEqual(urls("see \(pr) please", both), [pr])
    }

    func testAnAddressWithAKeyInsideIsNotFoundTwice() {
        let issue = "https://linear.app/acme/issue/APP-1234/fix-login"
        XCTAssertEqual(urls(issue, both), [issue])
    }

    func testAnAddressOfAnotherSiteIsIgnored() {
        XCTAssertEqual(urls("https://example.com/APP-1", both), [])
    }

    // MARK: Messy selections

    func testTheIssueIsFoundInsideASentence() {
        XCTAssertEqual(urls("Fixed in APP-1234: bulk actions (2 days ago).", both),
                       ["https://linear.app/acme/issue/APP-1234"])
    }

    func testSeveralThingsAreAllFoundInOrder() {
        XCTAssertEqual(urls("APP-1234 was merged in PR #512", both),
                       ["https://linear.app/acme/issue/APP-1234",
                        "https://github.com/acme/webapp/issues/512"])
    }

    func testStrayNumbersInASentenceAreIgnored() {
        XCTAssertEqual(urls("meeting at 10 with 3 people", both), [])
    }

    func testKeyLookalikesAreIgnoredWhenARealIssueIsThere() {
        XCTAssertEqual(urls("UTF-8 bug in APP-12, see COVID-19 note", both),
                       ["https://linear.app/acme/issue/APP-12"])
    }

    func testDatesAreNotKeys() {
        XCTAssertEqual(urls("released 2026-12-04", both), [])
    }

    func testTheSameIssueTwiceIsOfferedOnce() {
        XCTAssertEqual(urls("APP-1 and app-1 again", both), ["https://linear.app/acme/issue/APP-1"])
    }

    func testNewlinesInvisibleCharactersAndPunctuationAreCleaned() {
        XCTAssertEqual(urls("\n  \u{200B}“APP-1234”,\t\n", both), ["https://linear.app/acme/issue/APP-1234"])
        XCTAssertEqual(urls(" (1234). ", both).count, 2)
    }

    func testAHugeSelectionIsCut() {
        let text = String(repeating: "x ", count: 10_000) + "APP-1"
        XCTAssertEqual(urls(text, both), [])
    }

    func testNothingSelectedFindsNothing() {
        XCTAssertEqual(urls("   ", both), [])
        XCTAssertEqual(urls("APP-1", []), [])
    }

    func testMenuLabelsSayWhatWasFound() {
        let labels = QuickLinkDetector.matches(in: "app-9 and #3", links: both).map(\.label)
        XCTAssertEqual(labels, ["APP-9", "#3"])
    }

    // MARK: Spotlight, where the service is already chosen

    private func spotlight(_ text: String, _ link: QuickLink) -> String? {
        try? QuickLinkDetector.bestURL(in: text, link: link).get().absoluteString
    }

    func testSpotlightFindsTheIssueInPastedText() {
        XCTAssertEqual(spotlight("Fixed in APP-1234, see notes", linear),
                       "https://linear.app/acme/issue/APP-1234")
        XCTAssertEqual(spotlight("merged in PR #512 today", github),
                       "https://github.com/acme/webapp/issues/512")
    }

    func testSpotlightCleansAPlainNumber() {
        XCTAssertEqual(spotlight("  1234.\n", linear), "https://linear.app/acme/issue/APP-1234")
        XCTAssertEqual(spotlight("#42", linear), "https://linear.app/acme/issue/APP-42")
    }

    func testSpotlightStillReportsWhatIsWrong() {
        guard case .failure(let failure) = QuickLinkDetector.bestURL(in: " , ", link: linear) else {
            return XCTFail("nothing to open")
        }
        XCTAssertEqual(failure, .emptyInput)
    }

    // MARK: The selection shortcut

    func testTheSelectionShortcutIsControlOptionLUntilChanged() {
        let defaults = UserDefaults(suiteName: "quick-links-\(UUID().uuidString)")!
        XCTAssertEqual(QuickLinksStore(defaults: defaults).selectionShortcut.displayString, "⌃⌥L")
    }

    func testAChangedShortcutSurvivesARelaunch() {
        let defaults = UserDefaults(suiteName: "quick-links-\(UUID().uuidString)")!
        let custom = WindowShortcut(keyCode: 31, modifiers: [.maskControl, .maskAlternate])   // ⌃⌥O
        QuickLinksStore(defaults: defaults).selectionShortcut = custom
        XCTAssertEqual(QuickLinksStore(defaults: defaults).selectionShortcut, custom)
    }
}
