import CoreGraphics
import XCTest
@testable import Sarvkrit

/// The open-history shortcut is rebindable. These pin that the chosen binding is the one that
/// fires, that the old one stops being swallowed, and that the choice survives a relaunch.
final class ClipboardShortcutTests: XCTestCase {
    private let commandShift: CGEventFlags = [.maskCommand, .maskShift]
    private let keyV: Int64 = 9
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipboard-shortcut-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        // The feature publishes its binding to a shared static; put the default back.
        ClipboardHotkey.openShortcut = ClipboardHotkey.defaultOpen
    }

    private func makeFeature(_ defaults: UserDefaults) -> ClipboardFeature {
        ClipboardFeature(store: ClipboardStore(directory: directory), defaults: defaults)
    }

    func testTheDefaultIsCommandShiftC() {
        XCTAssertEqual(ClipboardSettings().openShortcut,
                       WindowShortcut(keyCode: ClipboardHotkey.keyC, modifiers: commandShift))
    }

    func testACustomShortcutOpensThePicker() {
        let custom = WindowShortcut(keyCode: keyV, modifiers: commandShift)
        XCTAssertEqual(ClipboardHotkey.match(keyCode: keyV, flags: commandShift, open: custom), .open)
    }

    func testTheOldShortcutIsLetThroughOnceRebound() {
        let custom = WindowShortcut(keyCode: keyV, modifiers: commandShift)
        XCTAssertNil(ClipboardHotkey.match(keyCode: ClipboardHotkey.keyC, flags: commandShift,
                                           open: custom))
    }

    func testRebindingKeepsTheDirectPasteShortcuts() {
        let custom = WindowShortcut(keyCode: keyV, modifiers: commandShift)
        XCTAssertEqual(ClipboardHotkey.match(keyCode: 18, flags: [.maskControl, .maskAlternate],
                                             open: custom), .pasteIndex(1))
    }

    func testTheChosenShortcutSurvivesARelaunch() {
        let defaults = UserDefaults(suiteName: "clipboard-shortcut-\(UUID().uuidString)")!
        let custom = WindowShortcut(keyCode: keyV, modifiers: commandShift)
        makeFeature(defaults).update { $0.openShortcut = custom }

        XCTAssertEqual(makeFeature(defaults).settings.openShortcut, custom)
    }

    func testSettingsSavedBeforeTheShortcutExistedLoadTheDefault() {
        let defaults = UserDefaults(suiteName: "clipboard-shortcut-\(UUID().uuidString)")!
        defaults.set(["historyLimit": 50], forKey: "clipboard.settings")

        let settings = makeFeature(defaults).settings
        XCTAssertEqual(settings.historyLimit, 50)
        XCTAssertEqual(settings.openShortcut, ClipboardHotkey.defaultOpen)
    }

    func testOtherPanesAreWarnedAboutTheChosenShortcut() {
        let defaults = UserDefaults(suiteName: "clipboard-shortcut-\(UUID().uuidString)")!
        let custom = WindowShortcut(keyCode: keyV, modifiers: commandShift)
        makeFeature(defaults).update { $0.openShortcut = custom }

        let verdict = ShortcutConflict.verdict(for: custom, existing: [:],
                                               assigningTo: WindowAction.allCases[0])
        guard case .conflictsWithFeature(let name) = verdict else {
            return XCTFail("the rebound shortcut should be flagged as the clipboard's")
        }
        XCTAssertTrue(name.contains("Clipboard"))
    }
}
