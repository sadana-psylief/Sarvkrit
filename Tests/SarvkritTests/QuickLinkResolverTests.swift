import XCTest
@testable import Sarvkrit

final class QuickLinkResolverTests: XCTestCase {
    private let linear = QuickLink(
        name: "Linear", pattern: "https://linear.app/acme/issue/{project}-{id}", defaultProject: "APP")
    private let github = QuickLink(
        name: "GitHub", pattern: "https://github.com/acme/{project}/issues/{id}",
        defaultProject: "webapp")
    private let search = QuickLink(name: "Notion", pattern: "https://www.notion.so/search?q={id}")

    private func url(_ input: String, _ link: QuickLink) -> String? {
        try? QuickLinkResolver.url(for: input, link: link).get().absoluteString
    }

    private func failure(_ input: String, _ link: QuickLink) -> QuickLinkResolver.Failure? {
        if case .failure(let failure) = QuickLinkResolver.url(for: input, link: link) { return failure }
        return nil
    }

    // MARK: Number only uses the default project

    func testANumberUsesTheDefaultProject() {
        XCTAssertEqual(url("1234", linear), "https://linear.app/acme/issue/APP-1234")
        XCTAssertEqual(url("512", github), "https://github.com/acme/webapp/issues/512")
    }

    func testAHashBeforeTheNumberIsIgnored() {
        XCTAssertEqual(url("#42", github), "https://github.com/acme/webapp/issues/42")
    }

    func testSpacesAroundTheInputAreIgnored() {
        XCTAssertEqual(url("  123 \n", linear), "https://linear.app/acme/issue/APP-123")
    }

    // MARK: A typed project wins

    func testAFullKeyUsesItsOwnProject() {
        XCTAssertEqual(url("ABC-123", linear), "https://linear.app/acme/issue/ABC-123")
    }

    func testARepoBeforeAHashUsesThatRepo() {
        XCTAssertEqual(url("other-repo#42", github), "https://github.com/acme/other-repo/issues/42")
    }

    func testAProjectMayContainADash() {
        XCTAssertEqual(QuickLinkResolver.splitProject("my-repo-7")?.project, "my-repo")
        XCTAssertEqual(QuickLinkResolver.splitProject("my-repo-7")?.id, "7")
    }

    func testTextThatIsNotProjectAndNumberIsNotSplit() {
        XCTAssertNil(QuickLinkResolver.splitProject("123"))
        XCTAssertNil(QuickLinkResolver.splitProject("-123"))
        XCTAssertNil(QuickLinkResolver.splitProject("ABC-"))
        XCTAssertNil(QuickLinkResolver.splitProject("ABC-12a"))
    }

    // MARK: Free text, for services without numbers

    func testAPatternWithoutProjectTakesAnyTextEscaped() {
        XCTAssertEqual(url("release notes", search), "https://www.notion.so/search?q=release%20notes")
    }

    func testTextIsEscapedSoItCannotChangeTheAddress() {
        XCTAssertEqual(url("a/b?c=d", search), "https://www.notion.so/search?q=a%2Fb%3Fc%3Dd")
    }

    // MARK: Errors, before anything opens

    func testEmptyInputIsAnError() {
        XCTAssertEqual(failure("", linear), .emptyInput)
        XCTAssertEqual(failure("  #", linear), .emptyInput)
    }

    func testANumberWithNoDefaultProjectIsAnError() {
        var link = linear
        link.defaultProject = " "
        XCTAssertEqual(failure("123", link), .noProject)
        XCTAssertEqual(url("ABC-123", link), "https://linear.app/acme/issue/ABC-123")
    }

    func testAPatternWithoutIDIsAnError() {
        let link = QuickLink(name: "Bad", pattern: "https://example.com/{project}", defaultProject: "X")
        XCTAssertEqual(failure("1", link), .missingIDPlaceholder)
    }

    func testOnlyWebAddressesOpen() {
        let file = QuickLink(name: "File", pattern: "file:///tmp/{id}")
        XCTAssertEqual(failure("1", file), .notAWebAddress)
        let app = QuickLink(name: "App", pattern: "javascript:{id}")
        XCTAssertEqual(failure("1", app), .notAWebAddress)
    }

    // MARK: Saving

    func testLinksSurviveARelaunch() {
        let defaults = UserDefaults(suiteName: "quick-links-\(UUID().uuidString)")!
        QuickLinksStore(defaults: defaults).links = [linear, github]
        XCTAssertEqual(QuickLinksStore(defaults: defaults).links, [linear, github])
    }

    func testNoSavedLinksMeansAnEmptyList() {
        let defaults = UserDefaults(suiteName: "quick-links-\(UUID().uuidString)")!
        XCTAssertEqual(QuickLinksStore(defaults: defaults).links, [])
    }
}
