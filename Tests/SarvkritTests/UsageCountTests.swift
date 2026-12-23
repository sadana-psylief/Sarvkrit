import AppKit
import SwiftUI
import XCTest
@testable import Sarvkrit

/// The daily count, and above all what it does not send. Nothing here touches the network.
@MainActor
final class UsageCountTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var sent: [URLRequest] = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC
    private var succeeds = true

    override func setUp() {
        super.setUp()
        suiteName = "ai.psylief.sarvkrit.usage.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        sent = []
        succeeds = true
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func make(available: Bool = true, onByDefault: Bool = true) -> UsageCount {
        UsageCount(isAvailable: available, onByDefault: onByDefault, defaults: defaults,
                   now: { [unowned self] in clock },
                   send: { [unowned self] request in
                       sent.append(request)
                       return succeeds
                   })
    }

    private func payload(_ request: URLRequest) throws -> [String: Any] {
        let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody))
        let root = try XCTUnwrap(body as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["type", "payload"])
        return try XCTUnwrap(root["payload"] as? [String: Any])
    }

    private let day: TimeInterval = 60 * 60 * 24

    // MARK: - What is sent

    /// The README lists these. If this fails, the README and the Settings text are now wrong.
    func testTheRequestHoldsOnlyWhatTheReadmeSays() throws {
        let request = UsagePing.request(
            .init(appVersion: "1.3.0", macOS: "27.2", chip: "Intel", isFirstThisMonth: true),
            websiteID: "site")
        let payload = try payload(request)

        XCTAssertEqual(Set(payload.keys), ["website", "hostname", "url", "name", "ip", "data"])
        XCTAssertEqual(payload["data"] as? [String: String],
                       ["version": "1.3.0", "macos": "27.2", "chip": "Intel",
                        "first_this_month": "yes"])
        XCTAssertEqual(request.allHTTPHeaderFields,
                       ["Content-Type": "application/json", "User-Agent": UsagePing.userAgent,
                        "Accept-Language": "en"])
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertNil(request.url?.query)
    }

    /// Umami makes a visitor out of these two, and a city out of the first.
    func testEveryMacLooksTheSameToUmami() throws {
        let one = UsagePing.request(
            .init(appVersion: "1.3.0", macOS: "27.2", chip: "Intel", isFirstThisMonth: true),
            websiteID: "site")
        let other = UsagePing.request(
            .init(appVersion: "1.4", macOS: "14.4", chip: "Apple silicon", isFirstThisMonth: false),
            websiteID: "site")
        XCTAssertEqual(try payload(one)["ip"] as? String, "192.0.2.1")
        XCTAssertEqual(try payload(other)["ip"] as? String, "192.0.2.1")
        XCTAssertEqual(one.allHTTPHeaderFields, other.allHTTPHeaderFields)
    }

    /// The site's visitors and page views stay its own only while this is a named event, and its
    /// own events are called download, coffee, install, star, share, source, license and
    /// release-notes.
    func testTheCountIsToldApartFromTheWebsite() throws {
        let payload = try payload(UsagePing.request(
            .init(appVersion: "1.3.0", macOS: "27.2", chip: "Intel", isFirstThisMonth: true),
            websiteID: UsagePing.websiteID))
        XCTAssertEqual(payload["name"] as? String, "app-active-today")
        XCTAssertEqual(payload["hostname"] as? String, "sarvkrit-app")
        XCTAssertEqual(payload["url"] as? String, "/app")
        XCTAssertNotNil(UUID(uuidString: try XCTUnwrap(payload["website"] as? String)))
    }

    /// Umami drops what looks like a bot and still answers 200, so nobody would notice.
    func testTheUserAgentLooksLikeABrowser() {
        XCTAssertTrue(UsagePing.userAgent.hasPrefix("Mozilla/5.0 ("))
        XCTAssertNil(UsagePing.userAgent.range(of: #"^\w+/[\d.]+$"#, options: .regularExpression))
    }

    func testTheMacIsDescribedCoarsely() {
        XCTAssertEqual(UsagePing.macOSVersion(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)), "27.2")
        XCTAssertTrue(["Apple silicon", "Intel"].contains(UsagePing.chip))
    }

    // MARK: - When

    func testNothingIsSentBeforeTheNoticeHasBeenSeen() async throws {
        let usage = make()
        await usage.countIfDue()
        clock += 30 * day
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 0)
    }

    func testAnUnansweredNoticeWaitsADay() async throws {
        let usage = make()
        usage.noticeWasShown()
        clock += day - 1
        // Seeing it again must not start the day over.
        usage.noticeWasShown()
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 0)

        clock += 1
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 1)
    }

    func testOKStartsCountingAndClosesTheNotice() async throws {
        let usage = make()
        XCTAssertTrue(usage.needsNotice)
        usage.isOn = true
        XCTAssertFalse(usage.needsNotice)
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 1)
    }

    func testTurnedOffSendsNothingAndStaysOff() async throws {
        let usage = make()
        usage.isOn = false
        XCTAssertFalse(usage.needsNotice)
        clock += 30 * day
        await usage.countIfDue()
        let relaunched = make()
        XCTAssertFalse(relaunched.isOn)
        await relaunched.countIfDue()
        XCTAssertEqual(sent.count, 0)
    }

    func testOnceADayEvenAcrossLaunchesAndSwitching() async throws {
        let usage = make()
        usage.isOn = true
        await usage.countIfDue()
        await usage.countIfDue()
        usage.isOn = false
        usage.isOn = true
        await usage.countIfDue()
        await make().countIfDue()
        XCTAssertEqual(sent.count, 1)

        clock += day
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 2)
    }

    func testAFailedCountIsTriedAgainTheSameDay() async throws {
        let usage = make()
        usage.isOn = true
        succeeds = false
        await usage.countIfDue()
        succeeds = true
        await usage.countIfDue()
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 2)
    }

    func testOnlyTheFirstCountOfAMonthSaysSo() async throws {
        let usage = make()
        usage.isOn = true
        for step in [0, day, 20 * day] {   // 15 January, 16 January, 5 February
            clock += step
            await usage.countIfDue()
        }
        let flags = try sent.map { try payload($0)["data"] as? [String: String] }
            .map { $0?["first_this_month"] }
        XCTAssertEqual(flags, ["yes", "no", "yes"])
    }

    // MARK: - Switched off for a whole build

    func testWithoutAWebsiteIDThereIsNothingToSeeOrSend() async throws {
        let usage = make(available: false)
        usage.isOn = true
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 0)
        XCTAssertFalse(make(available: false).needsNotice)
    }

    func testATestRunNeverCounts() {
        XCTAssertFalse(UsageCount.shared.isAvailable)
    }

    func testOptInCountsOnlyAfterAYes() async throws {
        let usage = make(onByDefault: false)
        XCTAssertTrue(usage.needsNotice)
        XCTAssertFalse(usage.isOn)
        usage.noticeWasShown()
        clock += 30 * day
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 0)

        usage.isOn = true
        await usage.countIfDue()
        XCTAssertEqual(sent.count, 1)
    }

    func testOptInNoIsRemembered() {
        let usage = make(onByDefault: false)
        usage.isOn = false
        XCTAssertFalse(usage.needsNotice)
    }

    // MARK: - Around it

    func testTheChoiceStaysOnThisMac() async throws {
        let usage = make()
        usage.noticeWasShown()
        usage.isOn = true
        await usage.countIfDue()
        let written = defaults.persistentDomain(forName: suiteName)?.keys.map { $0 } ?? []
        XCTAssertEqual(written.count, 4)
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
