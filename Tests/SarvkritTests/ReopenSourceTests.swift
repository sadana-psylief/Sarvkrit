import XCTest
@testable import Sarvkrit

final class ReopenSourceTests: XCTestCase {
    func testTheSpotlightActionRunnerDoesNotShowTheWindow() {
        XCTAssertFalse(ReopenSource.shouldShowWindow(senderProcessName: "BackgroundShortcutRunner"))
        XCTAssertFalse(ReopenSource.shouldShowWindow(senderProcessName: "linkd"))
    }

    func testTheDockAndASecondLaunchStillShowTheWindow() {
        XCTAssertTrue(ReopenSource.shouldShowWindow(senderProcessName: "Dock"))
        XCTAssertTrue(ReopenSource.shouldShowWindow(senderProcessName: "Finder"))
        XCTAssertTrue(ReopenSource.shouldShowWindow(senderProcessName: "launchservicesd"))
    }

    func testAnUnknownSenderStillShowsTheWindow() {
        // When in doubt, behave as before: relaunching is the way back in with the icon hidden.
        XCTAssertTrue(ReopenSource.shouldShowWindow(senderProcessName: nil))
    }

    func testTheNameOfThisProcessCanBeRead() {
        XCTAssertNotNil(ReopenSource.processName(of: getpid()))
        XCTAssertNil(ReopenSource.processName(of: 0))
    }
}
