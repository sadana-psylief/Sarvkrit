import Combine
import SwiftUI
import XCTest
@testable import Sarvkrit

/// How features' pages are put together. Which one shows is `MenuBarView`'s to decide.
final class TrayPanelTests: XCTestCase {

    private func makeState(features: [Feature], defaults: UserDefaults) -> AppState {
        AppState(
            features: features,
            store: FeatureStore(defaults: UserDefaults(suiteName: "traypanel.\(UUID())")!),
            permissions: PermissionsManager(),
            defaults: defaults
        )
    }

    private func panel(_ id: String, title: String? = nil, symbol: String = "circle") -> TrayPanel {
        TrayPanel(id: id, title: title ?? id.capitalized, symbolName: symbol) { EmptyView() }
    }

    // MARK: - Merging

    func testPanelsSharingAnIdBecomeOneTab() {
        // The five Sound features are one screen. Two tabs both called "Sound" would leak the fact
        // that Sarvkrit models them separately into the menu.
        let merged = TrayPanel.merged([
            panel("sound", title: "Sound"),
            panel("system"),
            panel("sound", title: "Sound"),
        ])
        XCTAssertEqual(merged.map(\.id), ["sound", "system"])
    }

    func testAMergedPanelKeepsTheFirstContributorsNameAndSymbol() {
        // Otherwise the panel would be named by whichever feature happened to be switched on last.
        let merged = TrayPanel.merged([
            panel("sound", title: "Sound", symbol: "slider.horizontal.3"),
            panel("sound", title: "Microphone", symbol: "mic"),
        ])
        XCTAssertEqual(merged.first?.title, "Sound")
        XCTAssertEqual(merged.first?.symbolName, "slider.horizontal.3")
    }

    func testAMergedPanelStaysWhereItsFirstContributorWas() {
        // A panel that moved along the strip when you switched a second feature on would be worse
        // than one that never moved at all: the tab you were aiming for would slide out from under
        // the pointer.
        let merged = TrayPanel.merged([
            panel("sound"), panel("system"), panel("sound"),
        ])
        XCTAssertEqual(merged.map(\.id), ["sound", "system"])
    }

    @MainActor
    func testAMergedRowShowsWhicheverContributorHasSomethingToShow() {
        let silent = panel("sound")
        let speaking = TrayPanel(id: "sound", title: "Sound", symbolName: "circle", accessory: Text("Speakers")) {
            EmptyView()
        }
        XCTAssertNotNil(TrayPanel.merged([silent, speaking]).first?.accessory)
        XCTAssertNil(TrayPanel.merged([silent, silent]).first?.accessory)
    }

    func testEveryPageHasANameForItsRow() {
        MainActor.assumeIsolated {
            for page in FeatureRegistry.makeAll().flatMap({ $0.trayPanels() }) {
                XCTAssertFalse(page.title.isEmpty, page.id)
                XCTAssertNotNil(NSImage(systemSymbolName: page.symbolName, accessibilityDescription: nil), page.id)
            }
        }
    }

    func testMergingLeavesDistinctPanelsAlone() {
        let ids = ["keep-awake", "sound", "system", "network"]
        XCTAssertEqual(TrayPanel.merged(ids.map { panel($0) }).map(\.id), ids)
    }

    // MARK: - What the registry actually contributes

    func testASwitchedOffFeatureContributesNoPanel() {
        let defaults = UserDefaults(suiteName: "traypanel.\(UUID())")!
        defer { defaults.removePersistentDomain(forName: defaults.description) }

        MainActor.assumeIsolated {
            let state = makeState(features: FeatureRegistry.makeAll(), defaults: defaults)
            let monitor = state.features.first { $0 is SystemMonitorFeature }!

            state.setEnabled(monitor, false)
            XCTAssertFalse(state.contributedTrayPanels.contains { $0.id == "system" })

            state.setEnabled(monitor, true)
            XCTAssertTrue(state.contributedTrayPanels.contains { $0.id == "system" })
        }
    }

    func testKeepAwakeKeepsItsPanelWhileSwitchedOff() {
        // The exception, and the reason `panelIsItsOwnSwitch` exists: the switch is the feature, so
        // hiding the panel would put "keep my Mac awake" behind a detour through Features.
        let defaults = UserDefaults(suiteName: "traypanel.\(UUID())")!
        defer { defaults.removePersistentDomain(forName: defaults.description) }

        MainActor.assumeIsolated {
            let state = makeState(features: FeatureRegistry.makeAll(), defaults: defaults)
            let keepAwake = state.features.first { $0 is KeepAwakeFeature }!

            state.setEnabled(keepAwake, false)
            XCTAssertTrue(state.contributedTrayPanels.contains { $0.id == "keep-awake" })
        }
    }

    func testOnlyFeaturesWithSomethingToShowWhileOffDoThat() {
        // A feature here must have a panel that draws something while switched off, which is what
        // the flag exists to protect. Water Reminder is the second: its count and log buttons work
        // with the reminders off — see the header of `WaterReminderFeature`. Any further one needs
        // its reason in its own header too.
        let owned = FeatureRegistry.makeAll().filter(\.panelIsItsOwnSwitch).map(\.id)
        XCTAssertEqual(owned, ["keep-awake", "water-reminder"])
    }
}
