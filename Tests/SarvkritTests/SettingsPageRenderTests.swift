import SwiftUI
import XCTest
@testable import Sarvkrit

/// Lays out every page of the main window. Set `SARVKRIT_PREVIEW_DIR` to look at them.
@MainActor
final class SettingsPageRenderTests: XCTestCase {

    private func appState(_ defaults: UserDefaults) -> AppState {
        AppState(features: FeatureRegistry.makeAll(), store: FeatureStore(defaults: defaults), defaults: defaults)
    }

    private func draw(_ view: some View, _ app: AppState, named name: String, height: CGFloat = 640) throws {
        for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let host = NSHostingView(rootView: view.environmentObject(app).tint(Theme.Palette.live))
            host.sizingOptions = []
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 520, height: height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            XCTAssertGreaterThan(rep.pixelsHigh, 0)
            window.close()
            guard let folder = ProcessInfo.processInfo.environment["SARVKRIT_PREVIEW_DIR"], !folder.isEmpty else { continue }
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("page-\(name)-\(scheme).png"))
        }
    }

    func testEveryFeaturePageLaysOut() throws {
        let app = appState(try XCTUnwrap(UserDefaults(suiteName: "pages.\(UUID())")))
        for feature in app.features {
            try draw(FeatureDetailView(feature: feature), app, named: feature.id)
        }
    }

    func testTheFirstRunAndGeneralPagesLayOut() throws {
        let app = appState(try XCTUnwrap(UserDefaults(suiteName: "pages.\(UUID())")))
        try draw(OnboardingView {}, app, named: "first-run")
        try draw(GeneralSettingsView(), app, named: "general")
        try draw(AboutView(), app, named: "about")
    }

    func testThePreviewShowsWhatTheRealNotchWould() {
        let now = Date()
        XCTAssertEqual(NotchMoments.Moment.recording.presentation(at: now),
                       .init(line: .recording(isPaused: false), ledge: .recording))
        XCTAssertEqual(NotchMoments.Moment.drop.presentation(at: now), .init(line: .drop(isOver: true), ledge: .drop))
        for moment in NotchMoments.Moment.allCases {
            XCTAssertNotNil(moment.presentation(at: now).ledge, moment.rawValue)
        }
    }

    func testTryingTheNotchPutsEverythingBack() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "trial.\(UUID())"))
        let notch = NotchFeature(defaults: defaults), keepAwake = KeepAwakeFeature(defaults: defaults)
        let app = AppState(features: [notch, keepAwake], store: FeatureStore(defaults: defaults), defaults: defaults)
        keepAwake.duration = .twoHours

        let before = NotchTrial.start(notch, keepAwake, in: app)
        XCTAssertTrue(notch.isActive)
        XCTAssertTrue(keepAwake.isRunning)
        XCTAssertEqual(try XCTUnwrap(keepAwake.remainingTime), 30 * 60, accuracy: 5)

        NotchTrial.stop(notch, keepAwake, in: app, putBack: before)
        XCTAssertFalse(notch.isActive)
        XCTAssertFalse(keepAwake.isRunning)
        XCTAssertEqual(keepAwake.duration, .twoHours)
    }

    /// Whatever sits above a page's scrolling part counts towards how small the window can be. Text that
    /// won't be squeezed makes that enormous, and then everything is drawn outside the window.
    func testNoPageMakesTheWindowTallerThanItsMinimum() throws {
        for isNew in [true, false] {
            let app = appState(try XCTUnwrap(UserDefaults(suiteName: "pages.\(UUID())")))
            app.hasCompletedOnboarding = !isNew
            for pane in isNew ? [nil] : app.features.map({ Optional($0.id) }) {
                app.pendingSidebarSelection = pane
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: Theme.Size.windowDefault),
                                      styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                let host = NSHostingView(rootView: MainWindowView().environmentObject(app))
                window.contentView = host
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                XCTAssertLessThanOrEqual(host.fittingSize.height, Theme.Size.windowDefault.height + 60,
                                         pane ?? "first run")
                window.close()
            }
        }
    }
}
