import AppKit
import SwiftUI
import XCTest
@testable import Sarvkrit

/// When this Mac may be counted, and what the count says. What is actually sent is the script's
/// doing: see `UpdateScriptTests`.
@MainActor
final class UsageCountTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var directory: URL!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suiteName = "ai.psylief.sarvkrit.usage.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func make(available: Bool = true, onByDefault: Bool = true) -> UsageCount {
        UsageCount(isAvailable: available, onByDefault: onByDefault, defaults: defaults,
                   directory: directory, now: { [unowned self] in clock })
    }

    /// What the script would find.
    private var file: String? {
        try? String(contentsOf: directory.appendingPathComponent("usage-count"), encoding: .utf8)
    }

    private let day: TimeInterval = 60 * 60 * 24

    // MARK: - What it says

    /// The README lists these. If this fails, the README and the Settings text are now wrong, and
    /// the website drops the count.
    func testTheFileHoldsOnlyWhatTheReadmeSays() throws {
        let usage = make()
        usage.isOn = true
        let text = try XCTUnwrap(file)
        XCTAssertNotNil(text.range(
            of: #"^version=\d+(\.\d+){1,2}&macos=\d+\.\d+&chip=(apple-silicon|intel)$"#,
            options: .regularExpression), text)
    }

    func testMacOSIsGivenWithoutThePatch() {
        XCTAssertEqual(UsagePing.macOSVersion(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)), "27.2")
    }

    // MARK: - When

    func testNothingIsAllowedBeforeTheNoticeHasBeenSeen() {
        let usage = make()
        usage.refresh()
        clock += day * 30
        usage.refresh()
        XCTAssertNil(file)
        XCTAssertTrue(usage.needsNotice)
    }

    func testAnUnansweredNoticeWaitsADay() {
        let usage = make()
        usage.noticeWasShown()
        clock += day - 60
        usage.noticeWasShown()   // Opening the menu again must not start the wait over.
        usage.refresh()
        XCTAssertNil(file)
        clock += 60
        usage.refresh()
        XCTAssertNotNil(file)
        XCTAssertTrue(usage.needsNotice, "it stays until it is answered")
    }

    func testOKAllowsItAtOnceAndClosesTheNotice() {
        let usage = make()
        usage.isOn = true
        XCTAssertNotNil(file)
        XCTAssertFalse(usage.needsNotice)
    }

    func testTurningItOffTakesEffectAtOnceAndStays() {
        let usage = make()
        usage.isOn = true
        usage.isOn = false
        XCTAssertNil(file)
        let nextLaunch = make()
        nextLaunch.refresh()
        XCTAssertNil(file)
        XCTAssertFalse(nextLaunch.isOn)
        XCTAssertFalse(nextLaunch.needsNotice)
    }

    func testOptInCountsOnlyAfterAYes() {
        let usage = make(onByDefault: false)
        XCTAssertTrue(usage.needsNotice)
        usage.noticeWasShown()
        clock += day * 30
        usage.refresh()
        XCTAssertNil(file)
        usage.isOn = true
        XCTAssertNotNil(file)
    }

    func testOptInNoIsRemembered() {
        let usage = make(onByDefault: false)
        usage.isOn = false
        XCTAssertFalse(usage.needsNotice)
        XCTAssertNil(file)
    }

    func testWhereItIsNotAvailableThereIsNothingToSeeOrSend() {
        let usage = make(available: false)
        usage.isOn = true
        usage.refresh()
        XCTAssertNil(file)
        XCTAssertFalse(usage.needsNotice)
    }

    func testATestRunNeverCounts() {
        XCTAssertFalse(UsageCount.shared.isAvailable)
    }

    // MARK: - Around it

    func testTheChoiceStaysOnThisMac() {
        let usage = make()
        usage.noticeWasShown()
        usage.isOn = true
        let written = defaults.persistentDomain(forName: suiteName)?.keys.map { $0 } ?? []
        XCTAssertEqual(written.count, 3)
        for key in written {
            XCTAssertTrue(SettingsBackup.keysThatStay.contains(key), "\(key) would travel")
        }
    }

    /// The switch in Settings can be scrolled out of sight, so opening Settings isn't being told.
    func testOnlyTheNoticeStartsTheWait() throws {
        let usage = make()
        func show(_ view: some View) {
            let host = NSHostingView(rootView: view.frame(width: 480, height: 300))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        show(Form { UsageCountSection(usage: usage) }.formStyle(.grouped))
        XCTAssertNil(defaults.object(forKey: UsageCount.shownKey))
        show(UsageCountNotice(usage: usage))
        XCTAssertNotNil(defaults.object(forKey: UsageCount.shownKey))
    }

    func testTheNoticeAndTheSwitchDraw() throws {
        for onByDefault in [true, false] {
            let usage = make(onByDefault: onByDefault)
            let notice = NSHostingView(rootView: UsageCountNotice(usage: usage)
                .frame(width: Theme.Size.dropdownWidth))
            notice.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(notice.fittingSize.height, 60)
            let form = NSHostingView(rootView: Form { UsageCountSection(usage: usage) }
                .formStyle(.grouped).frame(width: 480))
            form.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(form.fittingSize.height, 0)
        }
    }
}
