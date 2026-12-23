import AppIntents
import XCTest
@testable import Sarvkrit

/// What the Shortcuts actions do, and the reasons they give when they can't.
///
/// Nothing here touches the real settings, microphone or audio output. Whether the actions are
/// *listed* in the Shortcuts app depends on what Xcode writes into the bundle, which these can't see.
@MainActor
final class AutomationTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private var folder: URL!
    private var privileged: [String] = []

    private let keepAwakeID = "keep-awake"

    override func setUp() {
        super.setUp()
        suite = "test.automation.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        privileged = []
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func makeApp(_ features: [Feature]) -> AppState {
        AppState(features: features, store: FeatureStore(defaults: defaults), defaults: defaults)
    }

    private func makeKeepAwake() -> KeepAwakeFeature {
        KeepAwakeFeature(defaults: defaults) { [unowned self] in privileged.append($0); return true }
    }

    private func makeWater() -> WaterReminderFeature {
        WaterReminderFeature(defaults: defaults, store: HydrationStore(directory: folder),
                             usesTimers: false)
    }

    private func message(_ body: () throws -> Void) -> String? {
        do { try body(); return nil } catch AutomationError.message(let text) { return text } catch {
            return "unexpected: \(error)"
        }
    }

    /// A feature with nothing behind it, counting what it is told.
    private final class Probe: Feature {
        let id = "probe", title = "Probe", summary = "", details = "", symbolName = "circle"
        let category = FeatureCategory.system
        let requirements: Set<Requirement> = []
        var activations = 0
        func activate() { activations += 1 }
    }

    // MARK: - Switching features

    func testEachOperationLeavesTheSwitchWhereItSays() throws {
        let probe = Probe()
        let app = makeApp([probe])
        XCTAssertTrue(try Automation.set(.turnOn, featureID: "probe", in: app))
        XCTAssertTrue(try Automation.set(.turnOn, featureID: "probe", in: app))
        XCTAssertEqual(probe.activations, 1, "turning on twice must not restart it")
        XCTAssertFalse(try Automation.set(.toggle, featureID: "probe", in: app))
        XCTAssertFalse(app.isEnabled(probe))
        XCTAssertTrue(try Automation.set(.toggle, featureID: "probe", in: app))
        XCTAssertFalse(try Automation.set(.turnOff, featureID: "probe", in: app))
    }

    func testAFeatureThisCopyDoesNotHaveIsRefused() {
        let app = makeApp([Probe()])
        XCTAssertNotNil(message { _ = try Automation.set(.turnOn, featureID: "gone", in: app) })
    }

    func testAnActionDoesNotSwitchItsFeatureOn() {
        let app = makeApp([MuteMicrophoneFeature(defaults: defaults)])
        XCTAssertEqual(message { _ = try Automation.ready(MuteMicrophoneFeature.self, in: app) },
                       "Mute Microphone is turned off in Sarvkrit.")
        XCTAssertFalse(app.isEnabled(app.features[0]))
    }

    // MARK: - Keep Awake

    func testKeepAwakeTurnsOnForTheTimeGiven() throws {
        let feature = makeKeepAwake()
        let app = makeApp([feature])
        defer { app.setEnabled(feature, false) }
        try Automation.keepAwake(for: .oneHour, in: app)
        XCTAssertTrue(app.isEnabled(feature))
        XCTAssertTrue(feature.isRunning)
        XCTAssertEqual(feature.remainingTime ?? 0, 3_600, accuracy: 5)
    }

    func testAskingAgainStartsTheTimeAgain() throws {
        let feature = makeKeepAwake()
        let app = makeApp([feature])
        defer { app.setEnabled(feature, false) }
        try Automation.keepAwake(for: .oneHour, in: app)
        let first = try XCTUnwrap(feature.expiresAt)
        Thread.sleep(forTimeInterval: 0.05)
        try Automation.keepAwake(for: .oneHour, in: app)
        XCTAssertGreaterThan(try XCTUnwrap(feature.expiresAt), first)
    }

    /// The time running out leaves the switch on with nothing behind it.
    func testItStartsAgainAfterTheTimeRanOut() throws {
        let feature = makeKeepAwake()
        let app = makeApp([feature])
        defer { app.setEnabled(feature, false) }
        try Automation.keepAwake(for: .oneHour, in: app)
        feature.deactivate()
        XCTAssertFalse(feature.isRunning)
        try Automation.keepAwake(for: nil, in: app)
        XCTAssertTrue(feature.isRunning)
        XCTAssertEqual(feature.duration, .oneHour)
    }

    func testNothingThatNeedsAPasswordRuns() {
        defaults.set(true, forKey: KeepAwakeFeature.lidClosedKey)
        let feature = makeKeepAwake()
        let app = makeApp([feature])
        XCTAssertNotNil(message { try Automation.keepAwake(for: .oneHour, in: app) })
        XCTAssertNotNil(message { _ = try Automation.set(.turnOn, featureID: keepAwakeID, in: app) })
        XCTAssertFalse(app.isEnabled(feature))
        XCTAssertEqual(privileged, [])
    }

    func testSwitchingOffIsRefusedWhileSleepIsStillOursToRestore() {
        defaults.set([keepAwakeID], forKey: "enabledFeatureIDs")
        let feature = makeKeepAwake()
        let app = makeApp([feature])
        defer { defaults.set(false, forKey: KeepAwakeFeature.weSetFlagKey); app.setEnabled(feature, false) }
        XCTAssertTrue(app.isEnabled(feature))
        defaults.set(true, forKey: KeepAwakeFeature.weSetFlagKey)
        XCTAssertNotNil(message { _ = try Automation.set(.turnOff, featureID: keepAwakeID, in: app) })
        XCTAssertTrue(app.isEnabled(feature))
        XCTAssertEqual(privileged, [])
    }

    // MARK: - Water

    func testWaterIsCountedWithRemindersOff() throws {
        let water = makeWater()
        let app = makeApp([water])
        XCTAssertFalse(app.isEnabled(water))
        _ = try Automation.logWater(milliliters: nil, in: app)
        XCTAssertEqual(water.consumedToday, 250)
        _ = try Automation.logWater(milliliters: 329.6, in: app)
        XCTAssertEqual(water.consumedToday, 580)
        XCTAssertFalse(app.isEnabled(water))
    }

    func testAnAmountThatCannotBeADrinkIsRefused() {
        let water = makeWater()
        let app = makeApp([water])
        for amount in [0, -250, 0.2, 5_001, .infinity, .nan] {
            XCTAssertNotNil(message { _ = try Automation.logWater(milliliters: amount, in: app) },
                            "\(amount)")
        }
        XCTAssertEqual(water.consumedToday, 0)
    }

    // MARK: - Microphone

    func testAMuteThatDidNotTakeIsAnError() {
        func reading(muted: Bool, unsupported: Bool = false, device: Bool = true) -> MicrophoneMuter.Reading {
            .init(isMuted: muted, isUnsupported: unsupported, deviceName: "Mic", hasDevice: device)
        }
        XCTAssertNil(message { try Automation.checkMute(wanted: true, reading: reading(muted: true)) })
        XCTAssertNil(message { try Automation.checkMute(wanted: false, reading: reading(muted: false)) })
        XCTAssertNotNil(message { try Automation.checkMute(wanted: true, reading: reading(muted: false)) })
        XCTAssertNotNil(message { try Automation.checkMute(wanted: false, reading: reading(muted: true)) })
        XCTAssertNotNil(message {
            try Automation.checkMute(wanted: true, reading: reading(muted: true, unsupported: true))
        })
        XCTAssertNotNil(message {
            try Automation.checkMute(wanted: true, reading: reading(muted: true, device: false))
        })
    }

    // MARK: - Screenshots

    func testEachScreenshotModeStartsItsOwnCapture() {
        var started: [String] = []
        let feature = ScreenshotFeature()
        feature.captureArea = { started.append("area") }
        feature.captureWindow = { started.append("window") }
        feature.captureFullscreen = { started.append("fullscreen") }
        feature.captureScrolling = { started.append("scrolling") }
        feature.recognizeText = { started.append("text") }
        feature.showAllInOne = { started.append("allInOne") }
        ScreenshotMode.allCases.forEach { feature.perform($0.action) }
        XCTAssertEqual(started, ScreenshotMode.allCases.map(\.rawValue))
    }

    // MARK: - What Shortcuts shows

    func testEveryChoiceHasAName() {
        func check<T: AppEnum & CaseIterable>(_ type: T.Type) where T.AllCases: Collection {
            for choice in T.allCases {
                XCTAssertNotNil(T.caseDisplayRepresentations[choice], "\(T.self).\(choice)")
            }
        }
        check(SwitchOperation.self)
        check(MuteOperation.self)
        check(ScreenshotMode.self)
        check(KeepAwakeDuration.self)
    }

    /// The names are written out twice because Xcode reads them without running the code.
    func testDurationsReadTheSameAsInSettings() {
        for duration in KeepAwakeDuration.allCases {
            let shown = KeepAwakeDuration.caseDisplayRepresentations[duration]?.title
            XCTAssertEqual(shown.map { String(localized: $0) }, duration.title)
        }
    }

    func testAnAppMayListTenShortcutsAtMost() {
        XCTAssertLessThanOrEqual(SarvkritShortcuts.appShortcuts.count, 10)
    }
}
