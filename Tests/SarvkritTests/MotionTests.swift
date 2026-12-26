import AppKit
import SwiftUI
import XCTest
@testable import Sarvkrit

/// What is on screen part-way through a move. Both ends can be right while the middle is not.
@MainActor
final class MotionTests: XCTestCase {
    private let geometry = NotchGeometry(
        frame: CGRect(x: -30_000, y: -30_000, width: 1728, height: 1117), safeAreaTop: 32,
        left: CGRect(x: -30_000, y: -28_915, width: 771.5, height: 32),
        right: CGRect(x: -29_043.5, y: -28_915, width: 771.5, height: 32), menuBarHeight: 33)
    private let countdown = NotchPriority.Countdown(endsAt: Date().addingTimeInterval(1_800), total: 3_600)

    // MARK: The notch

    /// It grows out of the camera housing, which is solid black. See-through, it looks like a shadow of it.
    func testTheNotchIsSolidFromTheFirstFrame() throws {
        let panel = notchPanel(showing: .nothing)
        defer { panel.orderOut(nil) }
        show(.init(ledge: .actions(QuickAction.allCases)), in: panel)
        for column in try framesWhileMoving(panel) {
            let top = try XCTUnwrap(column.dropFirst(4).first)
            XCTAssertEqual(top.alpha, 1, accuracy: 0.01)
        }
    }

    /// A new line used to appear where the notch was going to be, and wait there for it.
    func testTheLineStaysOnTheEdgeAsTheNotchOpens() throws {
        let panel = notchPanel(showing: .init(line: .countdown(countdown)))
        defer { panel.orderOut(nil) }
        let level = NotchPriority.Level(kind: .volume, value: 1)
        show(.init(line: .level(level), ledge: .level(level)), in: panel)
        for column in try framesWhileMoving(panel) {
            let lowest = try XCTUnwrap(column.lastIndex { $0.alpha > 0.05 })
            let lowestBlack = try XCTUnwrap(column.lastIndex { $0.alpha > 0.95 && $0.red < 0.05 })
            XCTAssertLessThanOrEqual(lowest - lowestBlack, 4, "a gap between the notch and its line")
        }
    }

    // MARK: The menu panel

    /// The window catches up with a taller page over a quarter of a second. Until then the panel has to
    /// end where the window does, or its bottom corners are cut off square.
    func testTheMenuPanelKeepsItsCornersWhileItGrows() throws {
        let panel = MenuPanel()
        _ = panel.setContent(MenuPanelFrame(onHeight: { _ in }) { Color.clear.frame(height: 300) }, width: 200)
        panel.setFrame(CGRect(x: -30_000, y: -30_000, width: 200, height: 150), display: true)
        let bitmap = try picture(of: XCTUnwrap(panel.contentView))
        XCTAssertEqual(alpha(bitmap, x: 1, y: 1), 0, accuracy: 0.01, "top corner")
        XCTAssertEqual(alpha(bitmap, x: 1, y: 148), 0, accuracy: 0.01, "bottom corner")
        XCTAssertEqual(alpha(bitmap, x: 100, y: 148), 1, accuracy: 0.01)
    }

    // MARK: The Dock

    /// The bar moves inside a window that is already big enough. Resizing the window instead cut the bar
    /// off square, and showed the line sliding about by itself.
    func testTheDockWindowIsNeverSmallerThanTheMovingBar() throws {
        guard NSScreen.main != nil else { throw XCTSkip("needs a display") }
        let feature = DockFeature(
            store: DockStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            accounts: DockAccountStore(memory: DockAccountStore.Memory()))
        feature.store.updateActive { $0.autoHide = true }
        let controller = DockController()
        controller.configure(feature: feature, isNotchOn: { false })
        controller.show()
        defer { controller.hide() }
        let panel = try XCTUnwrap(controller.panel)
        let full = panel.frame

        feature.setCollapsed(true)
        XCTAssertEqual(panel.frame, full)
        wait(0.7)
        XCTAssertEqual(panel.frame.height, DockMetrics.lineWindow)
        feature.setCollapsed(false)
        XCTAssertEqual(panel.frame, full)
        // Back before the shrinking was due: it must not happen to the bar now showing.
        feature.setCollapsed(true)
        feature.setCollapsed(false)
        wait(0.7)
        XCTAssertEqual(panel.frame, full)
    }

    // MARK: Helpers

    private func notchPanel(showing presentation: NotchPriority.Presentation) -> NotchPanel {
        let panel = NotchPanel(geometry: geometry, events: .init())
        show(presentation, in: panel)
        wait(0.6)
        return panel
    }

    private func show(_ presentation: NotchPriority.Presentation, in panel: NotchPanel) {
        panel.show(presentation, overFullScreen: false, respondsToHover: true)
    }

    private func wait(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// The middle column of the panel, from the top down in points, every few frames until it is open.
    private func framesWhileMoving(_ panel: NotchPanel) throws -> [[(red: CGFloat, alpha: CGFloat)]] {
        let view = try XCTUnwrap(panel.contentView)
        return try (0..<10).map { _ in
            wait(0.03)
            let bitmap = try picture(of: view)
            return (0..<Int(view.bounds.height)).map { y in
                let colour = pixel(bitmap, x: view.bounds.midX, y: CGFloat(y))
                return (colour?.redComponent ?? 0, colour?.alphaComponent ?? 0)
            }
        }
    }

    private func picture(of view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func alpha(_ bitmap: NSBitmapImageRep, x: CGFloat, y: CGFloat) -> CGFloat {
        pixel(bitmap, x: x, y: y)?.alphaComponent ?? 0
    }

    /// From the top left, in points, whatever the scale of the display.
    private func pixel(_ bitmap: NSBitmapImageRep, x: CGFloat, y: CGFloat) -> NSColor? {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        return bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)
    }
}
