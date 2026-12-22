import XCTest
@testable import Sarvkrit

final class TmuxSelectionTests: XCTestCase {
    func testTheMostRecentlyUsedClientIsTheOneYouAreLookingAt() {
        XCTAssertEqual(TmuxSelection.mostRecentClient("1700000000 /dev/ttys001\n1700000900 /dev/ttys004\n",
                                                      now: 1700000930),
                       "/dev/ttys004")
        XCTAssertNil(TmuxSelection.mostRecentClient("", now: 1700000930))
        XCTAssertNil(TmuxSelection.mostRecentClient("garbage", now: 1700000930))
    }

    func testTmuxNotUsedForAWhileIsALeftoverAndIgnored() {
        XCTAssertNil(TmuxSelection.mostRecentClient("1700000000 /dev/ttys001\n", now: 1700000000 + 600))
        XCTAssertEqual(TmuxSelection.mostRecentClient("1700000000 /dev/ttys001\n", now: 1700000000 + 60),
                       "/dev/ttys001")
    }

    func testOnlyAPaneInCopyModeWithASelectionCounts() {
        XCTAssertEqual(TmuxSelection.paneWithSelection("%3 1 1\n"), "%3")
        XCTAssertNil(TmuxSelection.paneWithSelection("%3 1 0"), "copy mode but nothing selected")
        XCTAssertNil(TmuxSelection.paneWithSelection("%3 0 0"), "not in copy mode")
        XCTAssertNil(TmuxSelection.paneWithSelection(""))
    }

    func testOnlyABufferTheCopyMadeIsRead() {
        XCTAssertEqual(TmuxSelection.newBuffer(before: "buffer0\n", after: "buffer1\nbuffer0\n"), "buffer1")
        XCTAssertEqual(TmuxSelection.newBuffer(before: "", after: "buffer0\n"), "buffer0")
        XCTAssertNil(TmuxSelection.newBuffer(before: "buffer0\n", after: "buffer0\n"),
                     "nothing was copied, so the older buffer is left alone")
        XCTAssertNil(TmuxSelection.newBuffer(before: "", after: ""))
    }

    func testOutsideATerminalTmuxIsNotAsked() {
        XCTAssertNil(TmuxSelection.read(frontmostBundleID: "com.apple.TextEdit"))
        XCTAssertNil(TmuxSelection.read(frontmostBundleID: nil))
    }
}
