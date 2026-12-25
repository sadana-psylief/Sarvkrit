import AppKit
import SwiftUI
import XCTest
@testable import Sarvkrit

/// Lays out the menu panel and every page in it.
///
/// Against the data shapes that are actually hard: no samples at all, a history that is entirely gaps,
/// nothing playing. `MenuBarControllerTests` covers the window around it.
///
/// Set `SARVKRIT_PREVIEW_DIR` to also write a PNG per panel, which is how the layout gets looked at
/// rather than merely asserted about.
@MainActor
final class TrayPanelRenderTests: XCTestCase {

    /// Renders in a real window, parked far off any screen.
    ///
    /// Two simpler things were tried first and both lie about what these panels look like:
    ///
    /// - A windowless `NSHostingView` + `cacheDisplay` draws explicit colours and nothing else.
    ///   Every semantic style — `.primary`, `.secondary`, `.quaternary`, `.separator` — resolves to
    ///   transparent with no appearance context to resolve against, and semantic colour is the
    ///   house style, so the result was one accent-tinted tab on white.
    /// - `ImageRenderer` resolves those correctly but cannot draw an AppKit-backed control, and
    ///   `Tokens.swift`'s first rule is never to hand-roll a control AppKit provides. Every switch
    ///   and slider came out as a placeholder block — holes exactly where the controls are.
    ///
    /// A real window has both: a backing store for the styles and real `NSView`s for the switches.
    /// It is placed at -30000 so it is on no display, and closed in `defer`, so nothing can be
    /// stranded on screen even if an assertion throws.
    private func snapshot(_ view: some View, scheme: ColorScheme) throws -> NSBitmapImageRep {
        let host = NSHostingView(
            rootView: view
                .environmentObject(AppState.shared)
                .frame(width: Theme.Size.dropdownWidth)
                // What `MenuPanelFrame` and `MenuBarView` put around it in the real thing.
                .foregroundStyle(Theme.Palette.ink)
                .tint(Theme.Palette.live)
                .background(Theme.Palette.paper)
        )
        // Height comes from the content, never from the caller. Imposing one reproduced nothing
        // the user would ever see: the real panel is sized to its content by
        // `MenuBarController`, and a fixed frame instead let a tall panel draw straight over the
        // menu rows beneath it — an overlap that exists only in a bitmap nobody resized.
        let size = CGSize(width: Theme.Size.dropdownWidth,
                          height: max(1, host.fittingSize.height))
        host.frame = CGRect(origin: .zero, size: size)

        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000),
                                                  size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.close() }
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()

        // `MenuBarView` resolves its selection in `onAppear`, which lands *after* the first layout
        // pass. Capturing there caught a half-updated frame: the new panel's content drawn inside
        // the old panel's height, overlapping the rows beneath it. Letting the run loop turn is
        // what makes the bitmap show a settled view rather than a transitional one.
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        // Re-measure: resolving the selection can swap in a taller panel than the one that was
        // measured a moment ago.
        let settled = CGSize(width: size.width, height: max(1, host.fittingSize.height))
        window.setContentSize(settled)
        host.frame = CGRect(origin: .zero, size: settled)
        host.layoutSubtreeIfNeeded()
        // `display()`, not `displayIfNeeded()`. The window's backing store survives the selection
        // resolving, and a partial redraw left the previous panel's tab highlight and section
        // header still painted underneath the new one — two tabs looking selected at once, in a
        // bitmap and never in the app.
        window.display()

        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    private func write(_ rep: NSBitmapImageRep, named name: String) throws {
        guard let directory = PreviewDirectory.path
        else { return }
        try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }

    /// Every panel the registry can contribute, whether or not its feature is currently on — the
    /// point is that each one lays out, not that this Mac happens to have it switched on.
    private var allPanels: [TrayPanel] {
        TrayPanel.merged(AppState.shared.features.flatMap { $0.trayPanels() })
    }

    func testEveryContributedPanelLaysOut() throws {
        for panel in allPanels {
            for scheme in [ColorScheme.light, .dark] {
                let rep = try snapshot(
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        SectionHeader(panel.title)
                        panel.content()
                    }
                    .padding(Theme.Space.md),
                                   scheme: scheme)
                XCTAssertGreaterThan(rep.pixelsWide, 0, panel.id)
                try write(rep, named: "panel-\(panel.id)-\(scheme == .dark ? "dark" : "light")")
            }
        }
    }

    /// A page that would settle for less than its own height never settles in a window it sizes: each
    /// pass squeezes it again, and AppKit ends that with an exception.
    func testNoPageGivesUpHeightWhenSqueezed() {
        for panel in allPanels {
            let host = NSHostingController(rootView: panel.content()
                .environmentObject(AppState.shared)
                .frame(width: Theme.Size.dropdownWidth))
            let ideal = host.sizeThatFits(in: CGSize(width: Theme.Size.dropdownWidth, height: CGFloat.infinity))
            let squeezed = host.sizeThatFits(in: CGSize(width: Theme.Size.dropdownWidth, height: 1))
            XCTAssertEqual(squeezed.height, ideal.height, accuracy: 0.5, panel.id)
        }
    }

    func testTheFeaturesPanelLaysOutWithEverySwitchInIt() throws {
        // The tallest thing in the app by some margin — eighteen rows and seven headers — and the
        // one panel that has to scroll rather than grow.
        for scheme in [ColorScheme.light, .dark] {
            let rep = try snapshot(FeaturesPanelView().padding(Theme.Space.md),
                                   scheme: scheme)
            XCTAssertGreaterThan(rep.pixelsHigh, 0)
            try write(rep, named: "panel-features-\(scheme == .dark ? "dark" : "light")")
        }
    }

    /// Its own app state, so this neither shows nor changes what is switched on here.
    private func state(on ids: Set<String>) throws -> (AppState, MenuBarSources) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "menu.render.\(UUID())"))
        let app = AppState(features: FeatureRegistry.makeAll(), store: FeatureStore(defaults: defaults),
                           defaults: defaults)
        for feature in app.features { app.setEnabled(feature, ids.contains(feature.id)) }
        return (app, try XCTUnwrap(MenuBarSources(app.features)))
    }

    private func menu(_ app: AppState, _ sources: MenuBarSources, tools: [QuickAction],
                      page: String? = nil) -> some View {
        MenuBarView(sources: sources, actions: .init(available: tools), page: page).environmentObject(app)
    }

    func testThePanelLaysOutWithEverythingOff() throws {
        let (app, sources) = try state(on: [])
        for scheme in [ColorScheme.light, .dark] {
            let rep = try snapshot(menu(app, sources, tools: []), scheme: scheme)
            XCTAssertGreaterThan(rep.pixelsHigh, 0)
            try write(rep, named: "menu-off-\(scheme == .dark ? "dark" : "light")")
        }
    }

    func testThePanelOpensOnNowAndEachPageLaysOut() throws {
        let (app, sources) = try state(on: [
            "system-monitor", "audio-switcher", "displays", "shelf", "clipboard-history"])
        for _ in 0..<3 {
            sources.monitor.apply(sources.monitor.takeSnapshot())
            Thread.sleep(forTimeInterval: 0.3)
        }
        for page in [nil, "system", "power", "disks", MenuBarView.featuresID, "a page that has gone"] {
            for scheme in [ColorScheme.light, .dark] {
                let rep = try snapshot(menu(app, sources, tools: QuickAction.allCases, page: page), scheme: scheme)
                XCTAssertGreaterThan(rep.pixelsHigh, 0)
                try write(rep, named: "menu-\(page ?? "now")-\(scheme == .dark ? "dark" : "light")")
            }
        }
    }

    /// The panel the release pictures use. The readings are made up: the other drawings show the real
    /// disk, speakers and screens of whoever ran the tests.
    func testThePanelLaysOutWithSampleReadings() throws {
        let (app, sources) = try state(on: ["system-monitor", "shelf", "clipboard-history"])
        let gigabyte: UInt64 = 1_000_000_000
        sources.monitor.deactivate()
        for load in stride(from: 12.0, through: 34, by: 2) {
            sources.monitor.apply(SystemSnapshot(
                cpu: CPUSample(celsius: 46, usage: load, coreCount: 10),
                gpu: GPUSample(usage: load / 2, celsius: 41),
                power: PowerSample(source: .battery, watts: -9),
                battery: BatterySample(percent: 82, isCharging: false, isPresent: true),
                memory: MemorySample(used: 9 * gigabyte, pressure: .normal, total: 16 * gigabyte),
                disk: DiskSample(used: 180 * gigabyte, total: 500 * gigabyte, readPerSecond: 0, writePerSecond: 0),
                network: NetworkSample(downloadPerSecond: 2_400_000, uploadPerSecond: 180_000)))
        }
        for scheme in [ColorScheme.light, .dark] {
            let rep = try snapshot(menu(app, sources, tools: QuickAction.allCases), scheme: scheme)
            XCTAssertEqual(sources.monitor.reading.snapshot.battery?.percent, 82, "a real reading got in")
            try write(rep, named: "menu-sample-\(scheme == .dark ? "dark" : "light")")
        }
    }

    /// A monitor that has actually sampled this Mac, three times, so rates and history exist.
    ///
    /// Every rate is `nil` on the first sample — a rate needs two — so a panel rendered against a
    /// fresh feature is all dashes, which says nothing about whether real numbers fit their
    /// columns. This is the only way the previews show what a user sees.
    private func sampledMonitor() -> SystemMonitorFeature {
        let feature = SystemMonitorFeature(defaults: UserDefaults(suiteName: "preview.\(UUID())")!)
        feature.enabledMetrics = Set(MetricKind.allCases)
        for _ in 0..<3 {
            feature.apply(feature.takeSnapshot())
            // Real elapsed time: a rate over a zero interval is discarded by design.
            Thread.sleep(forTimeInterval: 0.4)
        }
        return feature
    }

    private func monitorPanels(_ feature: SystemMonitorFeature) -> [(String, AnyView)] {
        [
            ("system", AnyView(SystemPanelView(feature: feature))),
            ("network", AnyView(NetworkPanelView(feature: feature))),
            ("disks", AnyView(DisksPanelView(feature: feature))),
            ("power", AnyView(PowerPanelView(feature: feature))),
        ]
    }

    func testTheMonitorPanelsRenderAgainstRealReadings() throws {
        let feature = sampledMonitor()
        for (name, view) in monitorPanels(feature) {
            for scheme in [ColorScheme.light, .dark] {
                let rep = try snapshot(
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        SectionHeader(name)
                        view
                    }
                    .padding(Theme.Space.md),
                    scheme: scheme)
                XCTAssertGreaterThan(rep.pixelsHigh, 0, name)
                try write(rep, named: "live-\(name)-\(scheme == .dark ? "dark" : "light")")
            }
        }
    }

    func testTheDisplaysPanelRendersTheRealDisplays() throws {
        // The feature lists nothing until it is switched on, so a panel rendered against a fresh
        // one says only that the empty state lays out. This is the populated path.
        //
        // With no way to reach a monitor, so that drawing a picture sends nothing down a cable.
        let feature = DisplaysFeature(link: MonitorLink(findPorts: { [] }))
        feature.activate()
        defer { feature.deactivate() }
        XCTAssertFalse(feature.displays.isEmpty, "this Mac has at least one display")
        let deadline = Date().addingTimeInterval(5)
        while feature.displays.contains(where: feature.isWaiting(for:)), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }

        for scheme in [ColorScheme.light, .dark] {
            let rep = try snapshot(
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    SectionHeader("Displays")
                    DisplaysPanelView(feature: feature)
                }
                .padding(Theme.Space.md),
                scheme: scheme)
            XCTAssertGreaterThan(rep.pixelsHigh, 0)
            try write(rep, named: "live-displays-\(scheme == .dark ? "dark" : "light")")
        }
    }

    /// Stands in for the notification center, so switching the feature on in a render test can't
    /// raise a real permission prompt in the test host.
    private final class SilentNotifier: NotificationPosting {
        func permission(_ completion: @escaping (NotificationPermission) -> Void) { completion(.denied) }
        func requestPermission(_ completion: @escaping (NotificationPermission) -> Void) { completion(.denied) }
        func register(category: String, actions: [NotificationAction]) {}
        func post(id: String, category: String, title: String, body: String) {}
        func remove(ids: [String]) {}
        func onAction(category: String, _ handler: @escaping (String) -> Void) {}
    }

    func testTheWaterPanelAndPaneLayOutWithADayLogged() throws {
        // Fresh defaults and a scratch log, so the picture is the same on every machine and never
        // shows — or writes to — the developer's own water log.
        let suite = "water.render.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let now = Date()
        let feature = WaterReminderFeature(
            defaults: defaults, store: HydrationStore(directory: directory),
            notifier: SilentNotifier(), usesTimers: false, now: { now })
        feature.unit = .milliliters
        for daysAgo in 1...13 {
            feature.logDrink(milliliters: 1_000 + (daysAgo * 137) % 1_200,
                             at: now.addingTimeInterval(Double(-daysAgo) * 86_400))
        }
        feature.logDrink(milliliters: 250, at: now.addingTimeInterval(-3 * 3_600))
        feature.logDrink(milliliters: 500, at: now.addingTimeInterval(-3_600))
        feature.activate()
        defer { feature.deactivate() }

        for scheme in [ColorScheme.light, .dark] {
            let panel = try snapshot(
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    SectionHeader("Water")
                    WaterTrayView(feature: feature)
                }
                .padding(Theme.Space.md),
                scheme: scheme)
            XCTAssertGreaterThan(panel.pixelsHigh, 0)
            try write(panel, named: "live-water-\(scheme == .dark ? "dark" : "light")")

            let pane = try snapshot(
                WaterDetailView(feature: feature).frame(height: 1_400), scheme: scheme)
            XCTAssertGreaterThan(pane.pixelsHigh, 0)
            try write(pane, named: "pane-water-\(scheme == .dark ? "dark" : "light")")
        }
    }

    func testEveryMonitorPanelSurvivesAHistoryThatIsEntirelyGaps() throws {
        // The NaN-shaped case `SystemMonitorPaneRenderTests` pins for the window's pane: an all-gap
        // window is an empty y-domain, and a chart handed one draws nothing or crashes. All four
        // panels draw charts, so all four are exposed to it.
        let feature = AppState.shared.features.compactMap { $0 as? SystemMonitorFeature }.first!
        for (name, view) in monitorPanels(feature) {
            XCTAssertGreaterThan(try snapshot(view, scheme: .dark).pixelsHigh, 0, name)
        }
    }
}
