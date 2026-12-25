import AppKit
import XCTest
@testable import Sarvkrit

/// The notch's window handling real clicks, sent to it the way macOS would.
@MainActor
final class NotchPanelTests: XCTestCase {
    private let geometry = NotchGeometry(
        frame: CGRect(x: -30_000, y: -30_000, width: 1728, height: 1117), safeAreaTop: 32,
        left: CGRect(x: -30_000, y: -28_915, width: 771.5, height: 32),
        right: CGRect(x: -29_043.5, y: -28_915, width: 771.5, height: 32), menuBarHeight: 33)

    func testStopInTheNotchStopsTheRecording() {
        let hud = RecordingHUDController.shared
        let before = hud.onStop
        defer { hud.onStop = before }
        var stops = 0
        hud.onStop = { stops += 1 }

        let panel = NotchPanel(geometry: geometry, onHover: { _ in })
        panel.show(.init(line: .recording(isPaused: false), ledge: .recording), overFullScreen: true,
                   respondsToHover: true)
        defer { panel.orderOut(nil) }
        settle()
        XCTAssertFalse(panel.ignoresMouseEvents)
        // The last button in the row, in the middle of the ledge.
        click(panel, at: CGPoint(x: panel.frame.width - NotchGeometry.margin - Theme.Space.md - 12,
                                 y: NotchGeometry.margin + 18))
        XCTAssertEqual(stops, 1)
    }

    func testAMessageLetsTheClickThrough() {
        let panel = NotchPanel(geometry: geometry, onHover: { _ in })
        panel.show(.init(ledge: .message(.init(text: "Copied", symbolName: "doc"))), overFullScreen: true,
                   respondsToHover: false)
        defer { panel.orderOut(nil) }
        XCTAssertTrue(panel.ignoresMouseEvents)
    }

    private func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.6)) }

    private func click(_ panel: NSPanel, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { return XCTFail("no event") }
            panel.sendEvent(event)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
}
