import AppKit
import SwiftUI
import XCTest
@testable import Sarvkrit

final class MenuPanelPlacementTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 80, width: 1600, height: 895)
    private let icon = CGRect(x: 900, y: 976, width: 30, height: 24)

    private func frame(under icon: CGRect? = nil, height: CGFloat = 400, in area: CGRect? = nil) -> CGRect {
        MenuPanelPlacement.frame(under: icon ?? self.icon, size: CGSize(width: 420, height: height),
                                 in: area ?? visible)
    }

    func testItHangsUnderTheIconWhateverItsHeight() {
        for height in [200, 400, 800] as [CGFloat] {
            XCTAssertEqual(frame(height: height).maxY, visible.maxY - MenuPanelPlacement.gap)
            XCTAssertEqual(frame(height: height).minX, icon.minX)
        }
    }

    func testAnIconNearTheEdgeKeepsThePanelOnScreen() {
        let right = frame(under: CGRect(x: 1560, y: 976, width: 30, height: 24))
        XCTAssertEqual(right.maxX, visible.maxX - MenuPanelPlacement.gap)
        let left = frame(under: CGRect(x: 0, y: 976, width: 30, height: 24))
        XCTAssertEqual(left.minX, visible.minX + MenuPanelPlacement.gap)
    }

    func testAMenuBarThatHidesItselfIsStillCleared() {
        // The visible area then reaches the top of the screen.
        let whole = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        XCTAssertLessThan(frame(in: whole).maxY, icon.minY)
    }

    func testADisplayToTheLeft() {
        let other = CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        let icon = CGRect(x: -100, y: 1056, width: 30, height: 24)
        XCTAssertTrue(other.contains(frame(under: icon, in: other)))
    }

    func testTheTallestPanelStaysAboveTheDock() {
        let tallest = MenuPanelPlacement.maxHeight(under: icon, in: visible)
        XCTAssertEqual(frame(height: tallest).minY, visible.minY + MenuPanelPlacement.gap)
    }
}

/// The real icon and the real window. They need a menu bar, which a Mac always has.
@MainActor
final class MenuBarControllerTests: XCTestCase {
    private final class Height: ObservableObject {
        @Published var value: CGFloat = 200
        var appearances = 0
    }

    private struct Probe: View {
        @ObservedObject var height: Height
        var body: some View {
            Color.red.frame(height: height.value).onAppear { height.appearances += 1 }
        }
    }

    private let height = Height()
    private var controller: MenuBarController!
    private var app: AppState!

    override func setUp() async throws {
        app = AppState(features: FeatureRegistry.makeAll(),
                       store: FeatureStore(defaults: UserDefaults(suiteName: "menubar.\(UUID())")!),
                       defaults: UserDefaults(suiteName: "menubar.\(UUID())")!)
        controller = MenuBarController()
        controller.start(app: app) { [height] in AnyView(Probe(height: height)) }
        settle()
    }

    override func tearDown() async throws {
        controller.close()
        app.showMenuBarIcon = false
        settle()
    }

    private func settle(_ seconds: TimeInterval = 0.1) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testPressingTheIconOpensItAndPressingAgainClosesIt() throws {
        let button = try XCTUnwrap(controller.item?.button)
        XCTAssertNotNil(button.image)
        button.performClick(nil)
        XCTAssertTrue(controller.isOpen)
        button.performClick(nil)
        XCTAssertFalse(controller.isOpen)
    }

    func testEscapeClosesIt() throws {
        controller.open()
        let panel = try XCTUnwrap(controller.panel)
        panel.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
            keyCode: 53)))
        XCTAssertFalse(controller.isOpen)
    }

    func testClosingLetsGoOfTheContentAndOpeningStartsAfresh() throws {
        for opened in 1...2 {
            controller.open()
            settle()
            XCTAssertEqual(height.appearances, opened)
            controller.close()
            XCTAssertEqual(try XCTUnwrap(controller.panel?.contentView).subviews.count, 0)
        }
    }

    func testTheWindowFollowsTheContentAndItsTopStaysPut() throws {
        controller.open()
        settle()
        let panel = try XCTUnwrap(controller.panel)
        XCTAssertEqual(panel.frame.height, 200, accuracy: 1)
        let top = panel.frame.maxY
        for value in [420, 120] as [CGFloat] {
            height.value = value
            let deadline = Date().addingTimeInterval(1)
            while abs(panel.frame.height - value) > 0.5, Date() < deadline {
                settle(0.02)
                XCTAssertEqual(panel.frame.maxY, top, accuracy: 1, "it moved while resizing")
            }
            XCTAssertEqual(panel.frame.height, value, accuracy: 1)
        }
    }

    func testHidingTheIconTakesThePanelWithIt() {
        controller.open()
        app.showMenuBarIcon = false
        settle()
        XCTAssertNil(controller.item)
        XCTAssertFalse(controller.isOpen)
        app.showMenuBarIcon = true
        settle()
        XCTAssertNotNil(controller.item)
    }

    func testDraggingTheIconOffTheBarSwitchesItOff() throws {
        try XCTUnwrap(controller.item).isVisible = false
        settle()
        XCTAssertFalse(app.showMenuBarIcon)
    }
}
