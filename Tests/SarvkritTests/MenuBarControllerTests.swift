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

    func testAnIconThatIsNotInAMenuBarYetStillGetsAWholePanel() {
        for lost in [CGRect.zero, CGRect(x: 0, y: -24, width: 30, height: 24)] {
            let anchor = MenuPanelPlacement.anchor(icon: lost, in: visible)
            XCTAssertGreaterThan(MenuPanelPlacement.maxHeight(under: anchor, in: visible), 800)
            XCTAssertTrue(visible.contains(frame(under: anchor)))
        }
        XCTAssertEqual(MenuPanelPlacement.anchor(icon: icon, in: visible), icon)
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
        controller.start(app: app) { [height] _ in AnyView(Probe(height: height)) }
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
        let icon = controller.item?.button?.window?.frame ?? .zero
        XCTAssertEqual(panel.frame.height, 200, accuracy: 1, "with the icon at \(icon)")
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

final class MenuHeadlineTests: XCTestCase {
    private func make(_ icon: MenuBarIconState = .idle, recording: Bool = false, awake: Bool = false,
                      sleepDisabled: Bool = false, remaining: TimeInterval? = nil) -> MenuHeadline {
        .make(icon: icon, isRecording: recording, isKeptAwake: awake, sleepDisabled: sleepDisabled,
              remaining: remaining)
    }

    func testAQuietMac() {
        XCTAssertEqual(make(), .init(title: "All quiet", detail: "Your Mac sleeps as usual"))
    }

    func testARecordingComesBeforeEverything() {
        XCTAssertEqual(make(.cameraOn, recording: true).title, "Recording")
        XCTAssertEqual(make(.cameraOn).title, "The camera is on")
        XCTAssertEqual(make(.microphoneMuted).title, "Microphone muted")
    }

    func testItAlwaysSaysWhetherTheMacWillSleep() {
        XCTAssertEqual(make(.microphoneMuted, awake: true, remaining: 4_320).detail, "Awake for another 1 h 12 min")
        XCTAssertEqual(make(.awake, awake: true).detail, "Awake until you turn it off")
        XCTAssertEqual(make(.systemSleepDisabled, awake: true, sleepDisabled: true).detail,
                       "Won't sleep, even with the lid closed")
        // Left behind by a restart: Keep Awake is off and the Mac still can't sleep.
        XCTAssertEqual(make(.systemSleepDisabled, sleepDisabled: true).detail,
                       "Won't sleep, even with the lid closed")
        XCTAssertEqual(make(remaining: 600).detail, "Your Mac sleeps as usual", "a leftover countdown")
    }

    func testDurations() {
        XCTAssertEqual(MenuHeadline.duration(30), "minute")
        XCTAssertEqual(MenuHeadline.duration(28 * 60), "28 min")
        XCTAssertEqual(MenuHeadline.duration(7_200), "2 h")
    }
}

final class PaletteTests: XCTestCase {
    private typealias Palette = Theme.Palette

    private func luminance(_ hex: UInt32) -> Double {
        let linear = [hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF].map { byte -> Double in
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    private func contrastOnPaper(_ tone: Theme.Tone, _ appearance: NSAppearance.Name) -> Double {
        let values = [luminance(tone.hex(in: appearance)), luminance(Palette.paperTone.hex(in: appearance))].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    func testTextCanBeReadOnPaper() {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            XCTAssertGreaterThan(contrastOnPaper(Palette.inkTone, appearance), 7)
            XCTAssertGreaterThan(contrastOnPaper(Palette.inkQuietTone, appearance), 4.5)
        }
    }

    /// By name, since macOS only makes these two appearances while the setting is on.
    func testIncreaseContrastMakesTheFaintThingsPlain() {
        for appearance in [NSAppearance.Name.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua] {
            XCTAssertGreaterThan(contrastOnPaper(Palette.inkQuietTone, appearance), 7)
            XCTAssertGreaterThan(contrastOnPaper(Palette.hairlineTone, appearance), 3)
        }
    }
}
