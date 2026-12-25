import SwiftUI
import XCTest
@testable import Sarvkrit

final class DockLayoutTests: XCTestCase {
    func testNearestEdgePicksTheClosestSide() {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(DockLayout.nearestEdge(CGPoint(x: 500, y: 10), in: frame), .bottom)
        XCTAssertEqual(DockLayout.nearestEdge(CGPoint(x: 500, y: 790), in: frame), .top)
        XCTAssertEqual(DockLayout.nearestEdge(CGPoint(x: 8, y: 400), in: frame), .left)
        XCTAssertEqual(DockLayout.nearestEdge(CGPoint(x: 990, y: 400), in: frame), .right)
    }

    func testOriginSitsInsetAndCentered() {
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let size = CGSize(width: 200, height: 72)
        let origin = DockLayout.origin(edge: .bottom, barSize: size, visibleFrame: frame)
        XCTAssertEqual(origin.y, 8)
        XCTAssertEqual(origin.x, 400)
    }

    /// Nothing that opens at the notch by itself may come down over a bar along the top.
    func testABarAlongTheTopStaysClearOfTheNotch() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let size = CGSize(width: 600, height: 72)
        let bar = CGRect(origin: DockLayout.origin(edge: .top, barSize: size, visibleFrame: visible,
                                                   notchRoom: NotchLedge.oneRow), size: size)
        XCTAssertLessThanOrEqual(bar.maxY, visible.maxY - NotchLedge.oneRow)
        for edge in DockEdge.allCases where edge != .top {
            XCTAssertEqual(DockLayout.origin(edge: edge, barSize: size, visibleFrame: visible, notchRoom: 40),
                           DockLayout.origin(edge: edge, barSize: size, visibleFrame: visible))
        }
    }

    /// It was as thin as a flat one, which cut every widget off.
    func testAnUprightBarFitsItsWidestWidget() {
        var profile = DockProfile(name: "Side", items: [.clock, .worldClock, .cpu].map {
            DockItem(kind: .widget(DockWidget(kind: $0)))
        })
        profile.edge = .left
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let size = DockLayout.fittedSize(profile: profile, visibleFrame: visible)
        XCTAssertGreaterThanOrEqual(size.width, DockMetrics.plateWide + DockMetrics.padding * 2)
        XCTAssertGreaterThan(size.height, 3 * DockLayout.itemHeight(profile.items[0], size: profile.size))
        profile.items = Array(repeating: profile.items[0], count: 40)
        XCTAssertLessThanOrEqual(DockLayout.fittedSize(profile: profile, visibleFrame: visible).height, visible.height)
    }

    func testTheLibraryOpensBesideTheBarAndOnTheScreen() {
        let visible = CGRect(x: 100, y: 50, width: 1280, height: 800)
        for edge in DockEdge.allCases {
            let bar = CGSize(width: edge.isVertical ? 260 : 200, height: edge.isVertical ? 200 : 72)
            let frame = CGRect(origin: DockLayout.origin(edge: edge, barSize: bar, visibleFrame: visible), size: bar)
            let library = CGRect(origin: DockLayout.libraryOrigin(size: DockMetrics.library, bar: frame, edge: edge,
                                                                  visibleFrame: visible), size: DockMetrics.library)
            XCTAssertTrue(visible.contains(library), "\(edge)")
            XCTAssertFalse(library.intersects(frame), "\(edge)")
        }
    }

    func testDividersSetWidgetsApartAndLeaveAppsAlone() {
        let app = DockItem(kind: .app(path: "/System/Applications/Notes.app"))
        let other = DockItem(kind: .app(path: "/System/Applications/Mail.app"))
        let clock = DockItem(kind: .widget(DockWidget(kind: .clock)))
        let line = DockItem(kind: .separator)
        let items = [app, other, clock, line, app]
        XCTAssertFalse(DockLayout.needsDivider(before: app, in: items), "nothing before the first")
        XCTAssertFalse(DockLayout.needsDivider(before: other, in: items))
        XCTAssertTrue(DockLayout.needsDivider(before: clock, in: items))
        XCTAssertFalse(DockLayout.needsDivider(before: line, in: items), "it is one already")
    }

    func testOverflowScrollsOnlyPastTheMargin() {
        XCTAssertTrue(DockLayout.shouldScroll(contentExtent: 900, visibleExtent: 800))
        XCTAssertFalse(DockLayout.shouldScroll(contentExtent: 700, visibleExtent: 800))
    }

    func testWidgetWidthDoesNotChangeWithDockSize() {
        let item = DockItem(kind: .widget(DockWidget(kind: .clock)))
        let widths = DockSize.allCases.map { DockLayout.itemExtent(item, size: $0) }
        XCTAssertEqual(Set(widths).count, 1)
        XCTAssertEqual(widths[0], DockMetrics.plateRegular)
    }

    func testPlateWidthsAreStable() {
        XCTAssertEqual(DockLayout.plateWidth(for: .clock), DockMetrics.plateRegular)
        XCTAssertEqual(DockLayout.plateWidth(for: .worldClock), DockMetrics.plateWide)
        XCTAssertEqual(DockLayout.plateWidth(for: .cpu), DockMetrics.plateCompact)
        XCTAssertEqual(DockLayout.plateWidth(for: .search), DockMetrics.searchWidth)
    }
}

final class DockStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dock-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testRoundTrip() throws {
        let store = DockStore(directory: directory)
        store.materialize()
        store.updateActive { $0.name = "Studio" }
        let reloaded = DockStore(directory: directory)
        XCTAssertEqual(reloaded.document.activeProfile.name, "Studio")
        XCTAssertEqual(reloaded.document.activeProfile.items.count, 2)
    }

    func testCorruptFileIsPreserved() throws {
        let url = directory.appendingPathComponent("profiles.json")
        try Data("not json".utf8).write(to: url)
        let store = DockStore(directory: directory)
        XCTAssertTrue(store.document.activeProfile.items.isEmpty)
        store.updateActive { $0.name = "Replaced" }
        XCTAssertEqual(try String(contentsOf: url), "not json")
    }

    /// It is made at launch, with the Dock off for most people.
    func testNothingIsWrittenUntilTheDockIsUsed() {
        let unused = directory.appendingPathComponent("unused", isDirectory: true)
        let store = DockStore(directory: unused)
        XCTAssertFalse(FileManager.default.fileExists(atPath: unused.path))
        store.materialize()
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.wallpaperDirectory.path))
    }

    func testDuplicatingGivesEveryItemItsOwnIdentity() {
        let store = DockStore(directory: directory)
        store.updateActive { $0.items = [DockItem(kind: .widget(DockWidget(kind: .clock)))] }
        let feature = DockFeature(store: store, accounts: DockAccountStore(memory: DockAccountStore.Memory()))
        let original = store.document.activeProfile
        feature.duplicateActive()
        XCTAssertNotEqual(store.document.activeProfile.id, original.id)
        XCTAssertNotEqual(store.document.activeProfile.items[0].id, original.items[0].id)
        XCTAssertTrue(feature.deleteActive())
        XCTAssertEqual(store.document.activeProfile.id, original.id)
    }

    func testTheShortcutSurvivesBeingSaved() {
        XCTAssertEqual(DockDocument.defaultShortcut.displayString, "⌃⌥`")
        var document = DockDocument.empty()
        let shortcut = WindowShortcut(keyCode: 2, modifiers: [.maskCommand, .maskShift])
        document.shortcut = shortcut
        XCTAssertEqual(document.shortcut, shortcut)
    }

    func testDeleteRefusesTheLastProfile() {
        let store = DockStore(directory: directory)
        let feature = DockFeature(store: store, accounts: DockAccountStore(memory: DockAccountStore.Memory()))
        XCTAssertFalse(feature.deleteActive())
        XCTAssertEqual(store.document.profiles.count, 1)
    }
}

final class DockWidgetStateTests: XCTestCase {
    func testMonitorOffAsksToTurnItOn() {
        let phase = DockWidgetPhase.forFeature(enabled: false, title: "System Monitor")
        XCTAssertEqual(phase, .unavailable("Turn on System Monitor"))
        XCTAssertEqual(DockWidgetPhase.forFeature(enabled: true, title: "System Monitor"), .ready)
    }

    func testMissingTokenAsksForOne() {
        let phase = DockWidgetPhase.forConnected(hasToken: false, service: "GitHub")
        XCTAssertEqual(phase, .needsToken("Connect GitHub"))
        XCTAssertEqual(DockWidgetPhase.forConnected(hasToken: true, service: "GitHub"), .ready)
    }

    func testStaleCaptionAppearsAfterTwoIntervals() {
        let fetched = Date(timeIntervalSince1970: 0)
        let now = fetched.addingTimeInterval(12 * 60)
        XCTAssertEqual(DockWidgetPhase.staleCaption(fetchedAt: fetched, now: now), "Updated 12m ago")
        XCTAssertNil(DockWidgetPhase.staleCaption(fetchedAt: now, now: now))
    }

    func testEveryKindOfUnitStartsWithAPairItCanConvert() {
        for kind in ["temperature", "length", "currency"] {
            let units = DockConverter.defaults(for: kind)
            XCTAssertNotNil(DockConverter.convert(kind: kind, value: 1, from: units.from, to: units.to, rate: 2), kind)
            if let listed = DockConverter.units[kind] {
                XCTAssertTrue(listed.contains(units.from) && listed.contains(units.to), kind)
            }
        }
    }

    func testTemperatureConversion() {
        let value = DockConverter.convert(kind: "temperature", value: 0, from: "C", to: "F", rate: nil)
        XCTAssertEqual(value ?? 0, 32, accuracy: 0.01)
    }
}

final class DockProviderTests: XCTestCase {
    func testWeatherParsesTheOpenMeteoShape() throws {
        let json = """
        {"current":{"temperature_2m":26.2,"weather_code":1},"daily":{"time":["2026-06-17","2026-06-18","2026-06-19","2026-06-20"],"temperature_2m_max":[26,30,31,29]}}
        """.data(using: .utf8)!
        let reading = try XCTUnwrap(DockWeatherCode.parse(json))
        XCTAssertEqual(reading.celsius, 26.2, accuracy: 0.01)
        XCTAssertEqual(reading.days.count, 3)
        XCTAssertEqual(reading.days[0].label.count, 3)
        XCTAssertEqual(DockWeatherCode.symbol(for: 1), "cloud.sun")
    }

    func testGitHubCountsAndStars() throws {
        let notes = try XCTUnwrap(DockProviders.githubCount(Data("[{\"id\":1},{\"id\":2}]".utf8), caption: "Unread"))
        XCTAssertEqual(notes.value, "2")
        let search = try XCTUnwrap(DockProviders.githubCount(Data("{\"total_count\":4}".utf8), caption: "Assigned"))
        XCTAssertEqual(search.value, "4")
        let stars = try XCTUnwrap(DockProviders.githubStars(Data("{\"stargazers_count\":12,\"full_name\":\"a/b\"}".utf8)))
        XCTAssertEqual(stars.value, "12")
        XCTAssertEqual(stars.caption, "a/b")
    }

    func testLinearShopifyResendDubPolarPlausibleDataFast() throws {
        let issues = try XCTUnwrap(DockProviders.linearIssues(Data("""
        {"data":{"viewer":{"assignedIssues":{"nodes":[{},{}]}}}}
        """.utf8)))
        XCTAssertEqual(issues.value, "2")
        let cycle = try XCTUnwrap(DockProviders.linearCycle(Data("""
        {"data":{"cycles":{"nodes":[{"progress":0.42}]}}}
        """.utf8)))
        XCTAssertEqual(cycle.value, "42%")
        let shop = try XCTUnwrap(DockProviders.shopify(Data("""
        {"orders":[{"total_price":"10.00"},{"total_price":"5.50"}]}
        """.utf8)))
        XCTAssertEqual(shop.orders.value, "2")
        let resend = try XCTUnwrap(DockProviders.resend(Data("{\"data\":[{},{}],\"has_more\":true}".utf8)))
        XCTAssertEqual(resend.caption, "Recent")
        let dub = try XCTUnwrap(DockProviders.dubClicks(Data("{\"clicks\":9}".utf8)))
        XCTAssertEqual(dub.value, "9")
        let polar = try XCTUnwrap(DockProviders.polarRevenue(Data("{\"revenue\":2500}".utf8)))
        XCTAssertEqual(polar.value, "25")
        let plausible = try XCTUnwrap(DockProviders.plausible(Data("""
        {"results":{"visitors":{"value":18}}}
        """.utf8)))
        XCTAssertEqual(plausible.value, "18")
        let datafast = try XCTUnwrap(DockProviders.dataFast(Data("{\"data\":{\"visitors\":7}}".utf8)))
        XCTAssertEqual(datafast.value, "7")
    }

    /// The key is sent to this address.
    func testAShopAddressIsAlwaysShopify() {
        for typed in ["my-shop", "my-shop.myshopify.com", " https://My-Shop.myshopify.com/admin "] {
            XCTAssertEqual(DockRequests.shopHost(typed), "my-shop.myshopify.com", typed)
        }
        for typed in [nil, "", "my shop", "example.com", "my-shop.myshopify.com.example.com", "x@example.com",
                      "example.com#.myshopify.com"] {
            XCTAssertNil(DockRequests.shopHost(typed), typed ?? "nil")
        }
    }

    func testARepositoryIsAnOwnerAndAName() {
        XCTAssertEqual(DockRequests.repository(" apple/swift "), "apple/swift")
        for typed in ["", "swift", "a b/c", "a/b/c", "a/b?x=1"] { XCTAssertNil(DockRequests.repository(typed), typed) }
    }

    /// It used to ask the currency service about degrees, on every redraw.
    @MainActor
    func testRatesAreAskedForOnceADayAndOnlyForMoney() {
        var asked = 0
        let rates = DockCurrencyRates { _ in
            asked += 1
            return Data("{\"rates\":{\"EUR\":0.5}}".utf8)
        }
        let now = Date()
        let done = expectation(description: "asked")
        Task { @MainActor in
            await rates.refresh(from: "C", to: "F", now: now)
            XCTAssertEqual(asked, 0)
            await rates.refresh(from: "USD", to: "EUR", now: now)
            await rates.refresh(from: "USD", to: "EUR", now: now.addingTimeInterval(3600))
            XCTAssertEqual(asked, 1)
            XCTAssertEqual(rates.rate(from: "USD", to: "EUR"), 0.5)
            await rates.refresh(from: "USD", to: "EUR", now: now.addingTimeInterval(90_000))
            XCTAssertEqual(asked, 2)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    @MainActor
    func testEveryWidgetHasASymbolThatExists() {
        for kind in DockWidgetKind.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: nil), kind.symbolName)
        }
    }

    func testAccountMemoryNeverClaimsATokenItWasNotGiven() {
        let accounts = DockAccountStore(memory: DockAccountStore.Memory())
        XCTAssertFalse(accounts.hasToken(for: .github))
        XCTAssertEqual(
            DockWidgetPhase.forConnected(hasToken: accounts.hasToken(for: .github), service: "GitHub"),
            .needsToken("Connect GitHub")
        )
        accounts.save(DockCredential(token: "secret"), for: .github)
        XCTAssertTrue(accounts.hasToken(for: .github))
        XCTAssertEqual(accounts.credential(for: .github)?.token, "secret")
        accounts.remove(.github)
        XCTAssertFalse(accounts.hasToken(for: .github))
    }
}

@MainActor
final class DockPreviewTests: XCTestCase {
    func testTheBarAndLibraryLayOut() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dock-preview-\(UUID().uuidString)", isDirectory: true)
        let feature = DockFeature(
            store: DockStore(directory: directory),
            accounts: DockAccountStore(memory: DockAccountStore.Memory())
        )
        let bar = NSHostingView(rootView: DockView(feature: feature, store: feature.store).frame(width: 420, height: 72))
        bar.frame = CGRect(x: 0, y: 0, width: 420, height: 72)
        bar.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(bar.fittingSize.width, 0)

        let library = NSHostingView(rootView: DockLibraryView(feature: feature, onClose: {}))
        library.frame = CGRect(x: 0, y: 0, width: DockMetrics.library.width, height: DockMetrics.library.height)
        library.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(library.fittingSize.height, 0)

        if let directory = PreviewDirectory.path {
            try write(bar, named: "dock-bar.png", to: directory)
            try write(library, named: "dock-library.png", to: directory)
        }
        try? FileManager.default.removeItem(at: feature.store.wallpaperDirectory.deletingLastPathComponent())
    }

    private func write(_ host: NSView, named name: String, to directory: String) throws {
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}
