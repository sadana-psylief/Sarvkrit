import AppKit
import XCTest
@testable import Sarvkrit

/// The recording controls live in one place at a time: the pill, or the notch.
@MainActor
final class RecordingHUDPlacementTests: XCTestCase {
    private let hud = RecordingHUDController()

    override func tearDown() async throws {
        hud.dismiss()
    }

    private func pill(besides others: Set<ObjectIdentifier>) -> NSWindow? {
        NSApp.windows.first { $0 is FloatingPanel && $0.isVisible && !others.contains(ObjectIdentifier($0)) }
    }

    func testThePillKeepsTheWidthItsContentsNeed() throws {
        let others = Set(NSApp.windows.map(ObjectIdentifier.init))
        hud.notchTakesRecording = { false }
        hud.show(elapsed: { 134 }, dropped: { 0 })
        let pill = try XCTUnwrap(pill(besides: others))
        let measured = pill.frame.width
        // It used to shrink on the next pass through the run loop, not straight away.
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(pill.frame.width, measured, "the timer is cut off")
    }

    func testMovingToTheNotchAndBackNeverLosesTheControls() {
        let others = Set(NSApp.windows.map(ObjectIdentifier.init))
        hud.notchTakesRecording = { true }
        hud.show(elapsed: { 1 }, dropped: { 0 })
        XCTAssertNil(pill(besides: others))
        XCTAssertTrue(hud.isShowing, "⌃⇧⎋ relies on this to stop the recording")

        // Switched off, or the lid closed on the display that had it.
        hud.notchTakesRecording = { false }
        hud.placeControls()
        XCTAssertNotNil(pill(besides: others), "a recording with no way to stop it")

        hud.dismiss()
        XCTAssertNil(pill(besides: others))
        XCTAssertFalse(hud.isShowing)
    }
}
