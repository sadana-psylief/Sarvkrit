import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import Sarvkrit

final class NotchPriorityTests: XCTestCase {
    private typealias Situation = NotchPriority.Situation

    private let hour = NotchPriority.Countdown(endsAt: Date(timeIntervalSince1970: 3_600), total: 3_600)
    private let message = NotchPriority.Message(text: "Copied", symbolName: "doc")

    private func show(_ situation: Situation) -> NotchPriority.Presentation {
        NotchPriority.presentation(for: situation)
    }

    func testNothingLiveDrawsNothing() {
        XCTAssertEqual(show(Situation()), .nothing)
        XCTAssertEqual(show(Situation(isHovered: true)), .nothing)
        XCTAssertFalse(NotchPriority.respondsToHover(Situation()))
    }

    func testRecordingTakesTheLineFromKeepAwake() {
        let both = Situation(recording: .init(), keepAwake: .init(countdown: hour))
        XCTAssertEqual(show(both).line, .recording(isPaused: false))
        XCTAssertNil(show(both).ledge, "a recording under way keeps out of the way")
    }

    func testKeepAwakeWithNoEndHasNoLineButAnswersThePointer() {
        let endless = Situation(keepAwake: .init(countdown: nil))
        XCTAssertEqual(show(endless), .nothing)
        XCTAssertTrue(NotchPriority.respondsToHover(endless))

        var hovered = endless
        hovered.isHovered = true
        XCTAssertEqual(show(hovered).ledge, .keepAwake(nil, []))
    }

    func testRecordingControlsShowThemselvesWhenTheyAreNeeded() {
        XCTAssertEqual(show(Situation(recording: .init(isFresh: true))).ledge, .recording)
        XCTAssertEqual(show(Situation(recording: .init(isPaused: true))).ledge, .recording)
        XCTAssertEqual(show(Situation(recording: .init(hasDroppedFrames: true))).ledge, .recording)
        XCTAssertEqual(show(Situation(recording: .init(), isHovered: true)).ledge, .recording)
    }

    func testWithThePillShowingTheNotchIsOnlyALine() {
        let elsewhere = Situation(recording: .init(isPaused: true, isFresh: true, hasControls: false),
                                  keepAwake: .init(countdown: hour), isHovered: true)
        XCTAssertEqual(show(elsewhere).line, .recording(isPaused: true))
        XCTAssertNil(show(elsewhere).ledge)
        XCTAssertFalse(NotchPriority.respondsToHover(elsewhere), "it would only swallow clicks")
    }

    func testAMessageShowsOverARecordingButNeverUnderThePointer() {
        let recording = Situation(recording: .init(), message: message)
        XCTAssertEqual(show(recording).ledge, .message(message))
        XCTAssertEqual(show(recording).line, .recording(isPaused: false), "the line stays put")

        var hovered = recording
        hovered.isHovered = true
        XCTAssertEqual(show(hovered).ledge, .recording, "it would slide in front of Stop")
    }

    func testLongerMessagesStayLonger() {
        XCTAssertEqual(message.duration, 1.8)
        let long = NotchPriority.Message(text: String(repeating: "word ", count: 16), symbolName: "doc")
        XCTAssertGreaterThan(long.duration, 4)
        XCTAssertLessThanOrEqual(NotchPriority.Message(text: String(repeating: "x", count: 900), symbolName: "doc").duration, 6)
    }

    func testPointingAtAnIdleNotchOffersTheActions() {
        let idle = Situation(actions: [.capture, .shelf])
        XCTAssertEqual(show(idle), .nothing, "nothing is drawn until you point")
        XCTAssertTrue(NotchPriority.respondsToHover(idle))
        XCTAssertEqual(show(Situation(actions: [.capture, .shelf], isHovered: true)).ledge,
                       .actions([.capture, .shelf]))
    }

    func testTheActionsStayReachableWhileKeepingAwakeButNotWhileRecording() {
        let awake = Situation(keepAwake: .init(countdown: hour), actions: [.shelf], isHovered: true)
        XCTAssertEqual(show(awake).ledge, .keepAwake(hour, [.shelf]))
        let recording = Situation(recording: .init(), actions: [.shelf], isHovered: true)
        XCTAssertEqual(show(recording).ledge, .recording)
    }

    func testADragOverTheNotchComesBeforeEverything() {
        let busy = Situation(recording: .init(isPaused: true), keepAwake: .init(countdown: hour),
                             message: message, drag: .overTheNotch, isHovered: true)
        XCTAssertEqual(show(busy), .init(line: .drop(isOver: true), ledge: .drop))
    }

    func testADragElsewhereOnlyHints() {
        XCTAssertEqual(show(Situation(drag: .elsewhere)), .init(line: .drop(isOver: false)))
        XCTAssertEqual(show(Situation(recording: .init(), drag: .elsewhere)).line, .recording(isPaused: false))
    }

    func testAWarningTakesTheLineFromKeepAwakeButNotFromARecording() {
        let hot = NotchPriority.Message(text: "Hot", symbolName: "thermometer.high", isWarning: true)
        XCTAssertEqual(show(Situation(keepAwake: .init(countdown: hour), message: hot)).line, .warning)
        XCTAssertEqual(show(Situation(recording: .init(), message: hot)).line, .recording(isPaused: false))
        XCTAssertGreaterThan(hot.duration, message.duration)
    }

    func testTheVolumeShowsOverKeepAwakeButNeverOverStop() {
        let loud = NotchPriority.Level(kind: .volume, value: 0.5)
        let awake = Situation(keepAwake: .init(countdown: hour), level: loud, isHovered: true)
        XCTAssertEqual(show(awake), .init(line: .level(loud), ledge: .level(loud)))
        XCTAssertEqual(show(Situation(recording: .init(), level: loud, isHovered: true)).ledge, .recording)
        XCTAssertEqual(show(Situation(recording: .init(), level: loud)).line, .recording(isPaused: false))
        XCTAssertFalse(NotchPriority.Ledge.level(loud).takesClicks)
        XCTAssertEqual(loud.text, "50%")
    }

    func testEachActionBelongsToARealFeature() {
        let ids = Set(FeatureRegistry.makeAll().map(\.id))
        for action in QuickAction.allCases {
            XCTAssertTrue(ids.contains(action.featureID), "\(action) would never appear")
        }
    }

    func testOnlyAMessageLetsClicksThrough() {
        XCTAssertFalse(NotchPriority.Ledge.message(message).takesClicks)
        XCTAssertTrue(NotchPriority.Ledge.recording.takesClicks)
        XCTAssertTrue(NotchPriority.Ledge.keepAwake(nil, []).takesClicks)
    }

    func testKeepAwakeStaysOutOfFullScreen() {
        XCTAssertFalse(NotchPriority.appearsOverFullScreen(Situation(keepAwake: .init(countdown: hour))))
        XCTAssertTrue(NotchPriority.appearsOverFullScreen(Situation(recording: .init())))
        XCTAssertTrue(NotchPriority.appearsOverFullScreen(Situation(message: message)))
    }

    func testCountdownFraction() {
        XCTAssertEqual(hour.fraction(at: Date(timeIntervalSince1970: 0)), 1)
        XCTAssertEqual(hour.fraction(at: Date(timeIntervalSince1970: 2_700)), 0.25, accuracy: 0.0001)
        XCTAssertEqual(hour.fraction(at: Date(timeIntervalSince1970: 9_999)), 0)
        XCTAssertEqual(hour.fraction(at: Date(timeIntervalSince1970: -50)), 1, "a clock set back")
        XCTAssertEqual(NotchPriority.Countdown(endsAt: .distantFuture, total: 0).fraction(at: Date()), 0)
    }

    func testTheLineRedrawsOnlyAsOftenAsItMoves() {
        XCTAssertEqual(hour.tick(along: 250), 7.2, accuracy: 0.001)
        // A short one moves faster, and once a second it would be seen to jump.
        XCTAssertEqual(NotchPriority.Countdown(endsAt: Date(), total: 20).tick(along: 250), 0.04, accuracy: 0.001)
        // No more often than a display can show.
        XCTAssertEqual(NotchPriority.Countdown(endsAt: Date(), total: 1).tick(along: 250), 1 / 60, accuracy: 0.001)
    }

    func testTimeLeftReadsNaturally() {
        XCTAssertEqual(NotchPriority.timeLeft(-5), "Ending now")
        XCTAssertEqual(NotchPriority.timeLeft(20), "1 min left")
        XCTAssertEqual(NotchPriority.timeLeft(52 * 60), "52 min left")
        XCTAssertEqual(NotchPriority.timeLeft(3_600), "1 h left")
        XCTAssertEqual(NotchPriority.timeLeft(72 * 60), "1 h 12 min left")
    }
}

final class SystemKeyTests: XCTestCase {
    func testReadingAPress() {
        XCTAssertEqual(SystemKey.press(subtype: 8, data1: 0x0000_0A00), .init(key: .volumeUp, isDown: true))
        XCTAssertEqual(SystemKey.press(subtype: 8, data1: 0x0007_0B00), .init(key: .mute, isDown: false))
        XCTAssertEqual(SystemKey.press(subtype: 8, data1: 0x0003_0A01), .init(key: .brightnessDown, isDown: true),
                       "held down")
        XCTAssertNil(SystemKey.press(subtype: 8, data1: 0x0010_0A00), "play and pause is not ours")
        XCTAssertNil(SystemKey.press(subtype: 1, data1: 0x0000_0A00))
        XCTAssertEqual(SystemKey.key(keyCode: 144), .brightnessUp)
        XCTAssertNil(SystemKey.key(keyCode: 0), "the letter A")
    }

    func testStepsLandOnSixteenths() {
        XCTAssertEqual(SystemKey.step(0.5, up: true, fine: false), 0.5625)
        XCTAssertEqual(SystemKey.step(0.5, up: false, fine: false), 0.4375)
        XCTAssertEqual(SystemKey.step(0.5001, up: false, fine: false), 0.4375, "hardware rounds")
        XCTAssertEqual(SystemKey.step(0.52, up: true, fine: false), 0.5625, "onto the next step, not past it")
        XCTAssertEqual(SystemKey.step(0.5, up: true, fine: true), 0.515625)
        XCTAssertEqual(SystemKey.step(1, up: true, fine: false), 1)
        XCTAssertEqual(SystemKey.step(0.01, up: false, fine: false), 0)
    }

    func testEveryStepFromSilentToFullIsReached() {
        var level: Float = 0
        for _ in 0..<16 { level = SystemKey.step(level, up: true, fine: false) }
        XCTAssertEqual(level, 1)
        for _ in 0..<16 { level = SystemKey.step(level, up: false, fine: false) }
        XCTAssertEqual(level, 0)
    }

    func testOptionAloneIsLeftToMacOS() {
        XCTAssertTrue(SystemKey.isShortcutToSettings(.maskAlternate))
        XCTAssertFalse(SystemKey.isShortcutToSettings([.maskAlternate, .maskShift]))
        XCTAssertFalse(SystemKey.isShortcutToSettings([]))
    }

    func testAnOrdinaryKeyPassesUntouched() throws {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        guard case .pass = SystemKeyHandler().handle(event: event, type: .keyDown) else {
            return XCTFail("it swallowed a letter")
        }
    }

    /// Only lets go of the key, which changes no level.
    func testItTakesTheVolumeKeyOnceItHasLookedAtTheOutput() throws {
        let canSet = AudioSystem.defaultDevice(.output).map {
            AudioSystem.isSettable($0, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput)
        }
        try XCTSkipUnless(canSet == true, "needs a sound output with a volume")
        let release = try XCTUnwrap(NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, subtype: 8, data1: 0x0000_0B00, data2: -1)?.cgEvent)
        let type = try XCTUnwrap(CGEventType(rawValue: 14))
        let handler = SystemKeyHandler()
        try XCTSkipUnless(handler.start(), "needs Accessibility access")
        defer { handler.stop() }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            if case .swallow = handler.handle(event: release, type: type) { return }
        }
        XCTFail("it never took the key")
    }

    func testTheLevelShowsOverFullScreen() {
        XCTAssertTrue(NotchPriority.appearsOverFullScreen(
            NotchPriority.Situation(level: .init(kind: .volume, value: 0.5))))
    }

    func testWithNoOutputItCanControlTheKeyGoesToMacOS() throws {
        let press = try XCTUnwrap(NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, subtype: 8, data1: 0x0000_0A00, data2: -1)?.cgEvent)
        guard case .pass = SystemKeyHandler().handle(event: press, type: try XCTUnwrap(CGEventType(rawValue: 14)))
        else { return XCTFail("a key nobody acts on") }
    }
}

final class NotchWarningTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testOnlyRealTroubleWarns() {
        XCTAssertNil(NotchWarning.heat(.fair))
        XCTAssertEqual(NotchWarning.heat(.serious), .hot)
        XCTAssertNil(NotchWarning.memory(.warning), "macOS says this for hours on a Mac that is fine")
        XCTAssertEqual(NotchWarning.memory(.critical), .memoryFull)
    }

    func testItIsSaidOnceNotEveryTimeTheLimitIsCrossed() {
        var gate = NotchWarningGate()
        XCTAssertTrue(gate.shouldSay(.hot, from: .heat, at: start))
        XCTAssertFalse(gate.shouldSay(.hot, from: .heat, at: start + 5))
        XCTAssertFalse(gate.shouldSay(nil, from: .heat, at: start + 10))
        XCTAssertFalse(gate.shouldSay(.hot, from: .heat, at: start + 20), "hovering at the limit")
        XCTAssertFalse(gate.shouldSay(nil, from: .heat, at: start + 30))
        XCTAssertTrue(gate.shouldSay(.hot, from: .heat, at: start + 30 + NotchWarningGate.quietTime))
    }

    func testGettingWorseIsNewsAndGettingBetterIsNot() {
        var gate = NotchWarningGate()
        XCTAssertTrue(gate.shouldSay(.hot, from: .heat, at: start))
        XCTAssertTrue(gate.shouldSay(.veryHot, from: .heat, at: start + 60))
        XCTAssertFalse(gate.shouldSay(.hot, from: .heat, at: start + 9_999))
        XCTAssertTrue(gate.shouldSay(.memoryFull, from: .memory, at: start + 61), "a separate matter")
    }
}

final class NotchGeometryTests: XCTestCase {
    /// A 14-inch MacBook Pro at its default size, as macOS reports it.
    private let notched = NotchGeometry(
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), safeAreaTop: 32,
        left: CGRect(x: 0, y: 1085, width: 771.5, height: 32),
        right: CGRect(x: 956.5, y: 1085, width: 771.5, height: 32), menuBarHeight: 33)

    func testTheCutoutIsTheGapBetweenTheTwoAreas() {
        XCTAssertTrue(notched.hasNotch)
        XCTAssertEqual(notched.cutout, CGRect(x: 771.5, y: 1085, width: 185, height: 32))
    }

    func testALedgeGrowsDownwardsAndNeverSideways() {
        let closed = notched.panelFrame(ledgeHeight: 0)
        let open = notched.panelFrame(ledgeHeight: 40)
        XCTAssertEqual(closed.minX, open.minX)
        XCTAssertEqual(closed.width, open.width)
        XCTAssertEqual(open.maxY, 1117)
        XCTAssertEqual(closed.minY - open.minY, 40)
        XCTAssertEqual(open.midX, notched.cutout.midX)
        XCTAssertEqual(open.minX, open.minX.rounded(), "macOS would round it, and shift the line")
        XCTAssertLessThanOrEqual(open.width - notched.cutout.width, 10, "it would reach the menu bar's icons")
    }

    func testWithoutANotchItIsALineUnderTheMenuBar() {
        let plain = NotchGeometry(frame: CGRect(x: 1728, y: -300, width: 3440, height: 1440),
                                  safeAreaTop: 0, left: nil, right: nil, menuBarHeight: 24)
        XCTAssertFalse(plain.hasNotch)
        XCTAssertEqual(plain.cutout.height, 0)
        XCTAssertEqual(plain.cutout.midX, 1728 + 1720)
        XCTAssertEqual(plain.cutout.maxY, 1140 - 24)
        XCTAssertEqual(plain.panelFrame(ledgeHeight: 0).height, NotchGeometry.margin)
    }

    func testAHiddenMenuBarPutsTheLineAtTheTop() {
        let plain = NotchGeometry(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), safeAreaTop: 0,
                                  left: nil, right: nil, menuBarHeight: 0)
        XCTAssertEqual(plain.cutout.maxY, 1080)
    }

    func testAreasThatDoNotLeaveAGapAreNotANotch() {
        let odd = NotchGeometry(frame: CGRect(x: 0, y: 0, width: 1000, height: 800), safeAreaTop: 32,
                                left: CGRect(x: 0, y: 768, width: 500, height: 32),
                                right: CGRect(x: 500, y: 768, width: 500, height: 32), menuBarHeight: 24)
        XCTAssertFalse(odd.hasNotch)
    }
}

final class RimShapeTests: XCTestCase {
    func testItRunsFromTheTopLeftToTheTopRight() throws {
        let rect = CGRect(x: 10, y: 0, width: 180, height: 32)
        let path = RimShape(radius: 10).path(in: rect)
        XCTAssertEqual(path.boundingRect.width, 180, accuracy: 0.01)
        XCTAssertEqual(path.boundingRect.maxY, 32, accuracy: 0.01)
        let end = try XCTUnwrap(path.currentPoint)
        XCTAssertEqual(end.x, 190, accuracy: 0.01)
        XCTAssertEqual(end.y, 0, accuracy: 0.01)

        // A meter just started is on the left. Drawn the other way round it would fill backwards.
        XCTAssertLessThan(path.trimmedPath(from: 0, to: 0.1).boundingRect.maxX, 40)
    }

    func testWithNoHeightItIsAStraightLine() {
        let bounds = RimShape().path(in: CGRect(x: 0, y: 5, width: 100, height: 1.25)).boundingRect
        XCTAssertEqual(bounds.height, 0, accuracy: 0.001)
        XCTAssertEqual(bounds.width, 100, accuracy: 0.001)
    }
}

/// Lays out every state of the notch. With `SARVKRIT_PREVIEW_DIR` set it also writes each one as a
/// picture, on a light desktop with the menu bar drawn in, because the notch itself never appears in
/// a screenshot.
@MainActor
final class NotchRenderTests: XCTestCase {
    private let notched = NotchGeometry(
        frame: CGRect(x: 0, y: 0, width: 300, height: 120), safeAreaTop: 32,
        left: CGRect(x: 0, y: 88, width: 57.5, height: 32),
        right: CGRect(x: 242.5, y: 88, width: 57.5, height: 32), menuBarHeight: 33)
    private let plain = NotchGeometry(frame: CGRect(x: 0, y: 0, width: 300, height: 120), safeAreaTop: 0,
                                      left: nil, right: nil, menuBarHeight: 24)

    func testEveryStateDraws() throws {
        let countdown = NotchPriority.Countdown(endsAt: Date().addingTimeInterval(72 * 60), total: 7_200)
        let states: [(String, NotchPriority.Presentation)] = [
            ("recording", .init(line: .recording(isPaused: false))),
            ("recording-open", .init(line: .recording(isPaused: false), ledge: .recording)),
            ("awake", .init(line: .countdown(countdown))),
            ("awake-open", .init(line: .countdown(countdown), ledge: .keepAwake(countdown, []))),
            ("awake-actions", .init(line: .countdown(countdown),
                                    ledge: .keepAwake(countdown, QuickAction.allCases))),
            ("actions", .init(ledge: .actions(QuickAction.allCases))),
            ("actions-two", .init(ledge: .actions([.capture, .shelf]))),
            ("drop-elsewhere", .init(line: .drop(isOver: false))),
            ("drop-over", .init(line: .drop(isOver: true), ledge: .drop)),
            ("volume", .init(line: .level(.init(kind: .volume, value: 0.62)),
                             ledge: .level(.init(kind: .volume, value: 0.62)))),
            ("muted", .init(line: .level(.init(kind: .volume, value: 0.62, isMuted: true)),
                            ledge: .level(.init(kind: .volume, value: 0.62, isMuted: true)))),
            ("brightness", .init(line: .level(.init(kind: .brightness, value: 1)),
                                 ledge: .level(.init(kind: .brightness, value: 1)))),
            ("warning", .init(line: .warning, ledge: .message(.init(
                text: NotchWarning.veryHot.text, symbolName: NotchWarning.veryHot.symbolName, isWarning: true)))),
            ("awake-endless", .init(ledge: .keepAwake(nil, []))),
            ("message", .init(ledge: .message(.init(text: "Parked on the shelf",
                                                    symbolName: "tray.and.arrow.down.fill")))),
            ("message-long", .init(line: .recording(isPaused: false),
                                   ledge: .message(.init(text: "Quit and reopen Sarvkrit to finish enabling screenshots",
                                                         symbolName: "exclamationmark.triangle")))),
        ]
        for (place, geometry) in [("notch", notched), ("plain", plain)] {
            // Only a real notch is offered as a place to drop things.
            for (name, presentation) in states where geometry.hasNotch || !name.hasPrefix("drop") {
                let image = try draw(presentation, geometry)
                XCTAssertTrue(hasInk(image), "\(place)-\(name) drew nothing")
                if let folder = ProcessInfo.processInfo.environment["SARVKRIT_PREVIEW_DIR"], !folder.isEmpty {
                    let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(place)-\(name).png"))
                }
            }
        }
    }

    func testAMessageGetsTheRoomItNeeds() {
        let width = notched.cutout.width
        let short = NotchLedge.height(of: .message(.init(text: "Copied", symbolName: "doc")), width: width)
        let long = NotchLedge.height(
            of: .message(.init(text: String(repeating: "A long message ", count: 5), symbolName: "doc")), width: width)
        XCTAssertEqual(short, NotchLedge.height(of: .recording, width: width))
        XCTAssertGreaterThan(long, short)
    }

    private func draw(_ presentation: NotchPriority.Presentation,
                      _ geometry: NotchGeometry) throws -> NSBitmapImageRep {
        let model = NotchViewModel(geometry: geometry)
        let height = presentation.ledge.map { NotchLedge.height(of: $0, width: geometry.cutout.width) } ?? 0
        model.show(presentation, ledgeHeight: height)
        let size = CGSize(width: 300, height: 120)
        let barHeight = geometry.hasNotch ? 0 : 120 - geometry.cutout.maxY
        let host = NSHostingView(rootView: NotchView(model: model)
            .padding(.top, barHeight)
            .frame(width: size.width, height: size.height)
            .background(alignment: .top) { Color.white.opacity(0.4).frame(height: geometry.hasNotch ? 33 : barHeight) }
            .background(Color(red: 0.72, green: 0.79, blue: 0.86)))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }

    /// Whether anything was drawn on the pale backdrop: black, or one of the two line colours.
    private func hasInk(_ image: NSBitmapImageRep) -> Bool {
        (0..<image.pixelsWide).contains { x in
            (0..<image.pixelsHigh).contains { y in
                guard let color = image.colorAt(x: x, y: y) else { return false }
                return color.brightnessComponent < 0.3 || color.saturationComponent > 0.5
            }
        }
    }
}
