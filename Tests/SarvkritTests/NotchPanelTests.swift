import AppKit
import XCTest
@testable import Sarvkrit

/// The notch's window handling real clicks and drops, sent to it the way macOS would.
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

        let panel = NotchPanel(geometry: geometry, events: .init())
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
        let panel = NotchPanel(geometry: geometry, events: .init())
        panel.show(.init(ledge: .message(.init(text: "Copied", symbolName: "doc"))), overFullScreen: true,
                   respondsToHover: false)
        defer { panel.orderOut(nil) }
        XCTAssertTrue(panel.ignoresMouseEvents)
    }

    func testItCatchesADropOnlyWhileSomethingIsBeingDragged() {
        let panel = NotchPanel(geometry: geometry, events: .init())
        defer { panel.orderOut(nil) }
        panel.show(.init(line: .drop(isOver: false)), overFullScreen: true, respondsToHover: false,
                   acceptsDrops: true)
        XCTAssertFalse(panel.ignoresMouseEvents, "a window that ignores the mouse is not told about drags")
        panel.show(.nothing, overFullScreen: false, respondsToHover: false, acceptsDrops: false)
        XCTAssertTrue(panel.ignoresMouseEvents)
    }

    func testADropIsReportedAndHandedOver() throws {
        let board = NSPasteboard(name: .init("notch-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("Keep this", forType: .string)

        var over: [Bool] = []
        var dropped: String?
        let view = NotchContentView(events: .init(
            dragOver: { over.append($0) },
            drop: { dropped = $0.string(forType: .string); return true }))
        let drag = FakeDrag(board)
        XCTAssertEqual(view.draggingEntered(drag), .copy)
        view.draggingExited(drag)
        XCTAssertEqual(over, [true, false])
        XCTAssertTrue(view.performDragOperation(drag))
        XCTAssertEqual(dropped, "Keep this")
        XCTAssertTrue(view.registeredDraggedTypes.contains(.fileURL))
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

private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    init(_ pasteboard: NSPasteboard) { draggingPasteboard = pasteboard }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
