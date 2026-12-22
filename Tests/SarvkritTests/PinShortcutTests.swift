import AppKit
import XCTest
@testable import Sarvkrit

/// ⌃⇧P either unlocks or pins. It used to unlock and then pin the clipboard image as well.
@MainActor
final class PinShortcutTests: XCTestCase {
    private let controller = PinnedShotController.shared

    /// Never the general pasteboard, which belongs to whoever is running the tests.
    private func pasteboardWithImage() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        let image = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        return pasteboard
    }

    func testWithALockedPinItUnlocksAndDoesNotPin() {
        controller.closeAll()
        defer { controller.closeAll() }
        let pasteboard = pasteboardWithImage()
        defer { pasteboard.releaseGlobally() }

        AppDelegate.pinClipboardOrUnlock(pasteboard: pasteboard)
        XCTAssertEqual(controller.count, 1)
        controller.pins[0].isLocked = true

        AppDelegate.pinClipboardOrUnlock(pasteboard: pasteboard)
        XCTAssertFalse(controller.hasLockedPins)
        XCTAssertEqual(controller.count, 1)
    }

    /// Pins that aren't locked are no reason to refuse another.
    func testWithOnlyUnlockedPinsItPins() {
        controller.closeAll()
        defer { controller.closeAll() }
        let pasteboard = pasteboardWithImage()
        defer { pasteboard.releaseGlobally() }

        AppDelegate.pinClipboardOrUnlock(pasteboard: pasteboard)
        AppDelegate.pinClipboardOrUnlock(pasteboard: pasteboard)
        XCTAssertEqual(controller.count, 2)
    }
}
