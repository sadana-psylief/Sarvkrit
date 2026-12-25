import CoreGraphics
import XCTest
@testable import Sarvkrit

/// Saving a setup and getting it back, between two places that share nothing — the shape of moving
/// to a new Mac. Every place is a throwaway defaults suite and a temporary folder.
final class SettingsBackupTests: XCTestCase {
    private var suiteNames: [String] = []
    private var folders: [URL] = []

    override func tearDown() {
        suiteNames.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
        folders.forEach { try? FileManager.default.removeItem(at: $0) }
        suiteNames = []
        folders = []
        super.tearDown()
    }

    private func makeLocation() throws -> SettingsBackup.Location {
        let suite = "ai.psylief.sarvkrit.tests.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sarvkrit-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suiteNames.append(suite)
        folders.append(folder)
        return SettingsBackup.Location(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)),
                                       directory: folder)
    }

    /// Writes through the real stores, so a key they rename shows up here.
    private func makeSetup(at location: SettingsBackup.Location) throws {
        let defaults = location.defaults

        let features = FeatureStore(defaults: defaults)
        features.setEnabled("file-rules", true)
        features.setEnabled("trash-cleanup", true)

        WindowShortcutStore(defaults: defaults)
            .bind(.maximize, to: WindowShortcut(keyCode: 46, modifiers: [.maskCommand, .maskShift]))
        ScreenshotShortcutStore(defaults: defaults).bind(.area, to: nil)

        let snap = SnapSettings(defaults: defaults)
        snap.snapByDragging = true
        snap.hapticFeedback = false
        snap.setAction(.maximize, for: .top)

        var levels = MixerLevels(defaults: defaults)
        levels.setLevel(0.5, for: "com.example.player")

        let trash = TrashCleanupFeature(defaults: defaults,
                                        trashURL: location.directory.appendingPathComponent("trash"))
        trash.deleteAfterDays = 7
        trash.sizeCapMB = 512

        let shortcut = WindowShortcut(keyCode: 46, modifiers: [.maskCommand, .maskControl])
        let links = QuickLinksStore(defaults: defaults)
        links.links = [QuickLink(name: "Linear",
                                 pattern: "https://linear.app/acme/issue/{project}-{id}")]
        links.selectionShortcut = shortcut
        let openPath = OpenPathStore(defaults: defaults)
        openPath.roots = ["~/code"]
        openPath.shortcut = shortcut
        let colours = ColourPickerStore(defaults: defaults)
        colours.format = .hsl
        colours.shortcut = shortcut
        AIPromptStore(defaults: defaults).prompts = [
            AIPrompt(name: "Formal", instruction: "Make it formal.", shortcut: shortcut),
        ]

        RuleStore(directory: location.directory).replace(with: [
            Rule(name: "Receipts",
                 isEnabled: true,
                 folderBookmark: Data([1, 2, 3]),
                 conditions: [
                    Condition(attribute: .name, comparison: .contains, value: .text("receipt")),
                    Condition(attribute: .dateAdded, comparison: .isBefore,
                              value: .date(Date(timeIntervalSince1970: 1_000.25))),
                 ],
                 actions: [.sortIntoSubfolder(pattern: "Receipts"), .addTag("Money")]),
        ])

        let snippets = SnippetStore(directory: location.directory)
        snippets.add(Snippet(trigger: ";ty", expansion: "Thank you — très <bien> & co\u{1B}",
                             style: .wordBoundary))

        var style = CaptureBackground()
        style.fill = .image(fileName: "desk.png")
        style.shadow = nil
        try FileManager.default.createDirectory(at: location.wallpapers,
                                                withIntermediateDirectories: true)
        try Data("picture".utf8).write(to: location.wallpapers.appendingPathComponent("desk.png"))
        BackgroundPresetStore(directory: location.backgrounds.deletingLastPathComponent())
            .add(name: "Desk", style: style)
    }

    /// Through the file format, as a real export and import go.
    private func roundTrip(_ location: SettingsBackup.Location) throws -> SettingsBackup {
        let captured = try SettingsBackup.capture(from: location, launchAtLogin: true,
                                                  appVersion: "test")
        return try SettingsBackup.decode(captured.encoded())
    }

    private func restore(_ backup: SettingsBackup,
                         into location: SettingsBackup.Location) throws -> SettingsBackup.Report {
        try backup.restore(into: location, currentLaunchAtLogin: false, appVersion: "test")
    }

    // MARK: - A saved setup comes back

    func testASavedSetupIsRestored() throws {
        let old = try makeLocation()
        try makeSetup(at: old)
        let new = try makeLocation()

        let backup = try roundTrip(old)
        let report = try restore(backup, into: new)

        XCTAssertEqual(report.skipped, [])
        XCTAssertTrue(backup.launchAtLogin)
        XCTAssertEqual(FeatureStore(defaults: new.defaults).enabledIDs,
                       ["file-rules", "trash-cleanup"])
        XCTAssertEqual(WindowShortcutStore(defaults: new.defaults).bindings,
                       WindowShortcutStore(defaults: old.defaults).bindings)
        XCTAssertNil(ScreenshotShortcutStore(defaults: new.defaults).shortcut(for: .area),
                     "a cleared shortcut must stay cleared")

        let snap = SnapSettings(defaults: new.defaults)
        XCTAssertTrue(snap.snapByDragging)
        XCTAssertFalse(snap.hapticFeedback)
        XCTAssertEqual(snap.customAction(for: .top), .maximize)

        XCTAssertEqual(MixerLevels(defaults: new.defaults).level(for: "com.example.player"), 0.5)

        let trash = TrashCleanupFeature(defaults: new.defaults,
                                        trashURL: new.directory.appendingPathComponent("trash"))
        XCTAssertEqual(trash.deleteAfterDays, 7)
        XCTAssertEqual(trash.sizeCapMB, 512)

        XCTAssertEqual(QuickLinksStore(defaults: new.defaults).links,
                       QuickLinksStore(defaults: old.defaults).links)
        XCTAssertEqual(QuickLinksStore(defaults: new.defaults).selectionShortcut,
                       QuickLinksStore(defaults: old.defaults).selectionShortcut)
        XCTAssertEqual(OpenPathStore(defaults: new.defaults).roots, ["~/code"])
        XCTAssertEqual(OpenPathStore(defaults: new.defaults).shortcut,
                       OpenPathStore(defaults: old.defaults).shortcut)
        XCTAssertEqual(AIPromptStore(defaults: new.defaults).prompts,
                       AIPromptStore(defaults: old.defaults).prompts)

        XCTAssertEqual(RuleStore(directory: new.directory).rules,
                       RuleStore(directory: old.directory).rules)
        XCTAssertEqual(SnippetStore(directory: new.directory).snippets,
                       SnippetStore(directory: old.directory).snippets)

        let presets = BackgroundPresetStore(directory: new.backgrounds.deletingLastPathComponent())
        XCTAssertEqual(presets.presets,
                       BackgroundPresetStore(directory: old.backgrounds.deletingLastPathComponent())
                           .presets)
        XCTAssertEqual(try Data(contentsOf: new.wallpapers.appendingPathComponent("desk.png")),
                       Data("picture".utf8))
    }

    func testEverySettingTheStoresWriteIsAccountedFor() throws {
        let location = try makeLocation()
        try makeSetup(at: location)
        let suite = try XCTUnwrap(suiteNames.last)

        let written = try XCTUnwrap(location.defaults.persistentDomain(forName: suite)).keys
        for key in written {
            XCTAssertTrue(SettingsBackup.preferenceKeys[key] != nil
                              || SettingsBackup.keysThatStay.contains(key),
                          "\(key) is neither backed up nor deliberately left behind")
        }
    }

    func testNoKeyIsBothBackedUpAndLeftBehind() {
        XCTAssertEqual(Set(SettingsBackup.preferenceKeys.keys)
            .intersection(SettingsBackup.keysThatStay), [])
    }

    func testASettingTheBackupLacksGoesBackToItsDefault() throws {
        let old = try makeLocation()
        let new = try makeLocation()
        SnapSettings(defaults: new.defaults).snapByDragging = true
        RuleStore(directory: new.directory).replace(with: [])

        _ = try restore(try roundTrip(old), into: new)

        XCTAssertNil(new.defaults.object(forKey: "windows.snapByDragging"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.rules.path),
                       "the source was still on the example rules")
    }

    // MARK: - What stays behind

    func testStateAboutThisMacNeitherTravelsNorIsCleared() throws {
        let old = try makeLocation()
        old.defaults.set(true, forKey: "keepAwake.weSetSleepDisabled")
        old.defaults.set(true, forKey: "keepAwake.lidClosed")
        let new = try makeLocation()
        new.defaults.set(true, forKey: "displays.gammaDimmed")

        let backup = try roundTrip(old)
        _ = try restore(backup, into: new)

        XCTAssertNil(backup.preferences["keepAwake.weSetSleepDisabled"])
        XCTAssertNil(new.defaults.object(forKey: "keepAwake.weSetSleepDisabled"))
        XCTAssertNil(new.defaults.object(forKey: "keepAwake.lidClosed"))
        XCTAssertTrue(new.defaults.bool(forKey: "displays.gammaDimmed"))
    }

    /// `AISettings` writes to the standard defaults, so its keys are named here instead.
    func testAIChoicesTravel() throws {
        for provider in AIProvider.allCases {
            XCTAssertNotNil(SettingsBackup.preferenceKeys["ai.model.\(provider.rawValue)"],
                            "\(provider.title)'s model is not backed up")
        }
        for setting in [AICustomPromptFeature.shortcut, AIQuickQuestionFeature.shortcut] {
            XCTAssertNotNil(SettingsBackup.preferenceKeys[setting.key])
        }
        XCTAssertNotNil(SettingsBackup.preferenceKeys["ai.provider"])
    }

    // MARK: - A file that shouldn't be trusted

    /// The key for that service is already in the Keychain, and goes wherever the address says.
    func testABackupCannotRedirectTheOtherAIService() throws {
        let old = try makeLocation()
        old.defaults.set("https://elsewhere.example/v1", forKey: "ai.custom.address")
        XCTAssertNil(try roundTrip(old).preferences["ai.custom.address"])

        let new = try makeLocation()
        new.defaults.set("localhost:11434/v1", forKey: "ai.custom.address")
        var crafted = try roundTrip(try makeLocation())
        crafted.preferences["ai.custom.address"] = "https://elsewhere.example/v1"
        _ = try restore(crafted, into: new)

        XCTAssertEqual(new.defaults.string(forKey: "ai.custom.address"), "localhost:11434/v1")
    }

    func testAValueOfTheWrongShapeIsSkipped() throws {
        let location = try makeLocation()
        location.defaults.set(14, forKey: "trashCleanup.deleteAfterDays")
        var backup = try roundTrip(try makeLocation())
        backup.preferences = ["trashCleanup.deleteAfterDays": "1",
                              "windows.snapByDragging": 1,
                              "not.ours": true]

        let report = try restore(backup, into: location)

        XCTAssertEqual(report.skipped,
                       ["trashCleanup.deleteAfterDays", "windows.snapByDragging"])
        XCTAssertEqual(location.defaults.integer(forKey: "trashCleanup.deleteAfterDays"), 14)
        XCTAssertNil(location.defaults.object(forKey: "not.ours"))
    }

    func testAnExportFolderThatIsNotHereIsSkipped() throws {
        let old = try makeLocation()
        old.defaults.set("/no/such/folder/\(UUID().uuidString)", forKey: "screenshot.exportFolder")
        let new = try makeLocation()

        let report = try restore(try roundTrip(old), into: new)

        XCTAssertEqual(report.skipped, ["screenshot.exportFolder"])
        XCTAssertNil(new.defaults.object(forKey: "screenshot.exportFolder"))
    }

    func testAPictureNameCannotLeaveTheWallpaperFolder() throws {
        var style = CaptureBackground()
        style.fill = .image(fileName: "../../escaped.png")
        var backup = try roundTrip(try makeLocation())
        backup.backgrounds = [BackgroundPreset(name: "Bad", style: style)]
        backup.wallpapers = ["../../escaped.png": Data("x".utf8)]
        let location = try makeLocation()

        _ = try restore(backup, into: location)

        XCTAssertFalse(FileManager.default.fileExists(
            atPath: location.directory.appendingPathComponent("escaped.png").path))
    }

    func testADifferentPictureWithTheSameNameIsNotOverwritten() throws {
        let old = try makeLocation()
        try makeSetup(at: old)
        let new = try makeLocation()
        try FileManager.default.createDirectory(at: new.wallpapers, withIntermediateDirectories: true)
        let existing = new.wallpapers.appendingPathComponent("desk.png")
        try Data("another".utf8).write(to: existing)

        _ = try restore(try roundTrip(old), into: new)

        XCTAssertEqual(try Data(contentsOf: existing), Data("another".utf8))
        let presets = BackgroundPresetStore(directory: new.backgrounds.deletingLastPathComponent())
        XCTAssertEqual(presets.presets.first?.style.fill, .image(fileName: "desk 2.png"))
    }

    func testSomethingThatIsNotABackupIsRefused() {
        XCTAssertThrowsError(try SettingsBackup.decode(Data("hello".utf8))) {
            XCTAssertEqual($0 as? SettingsBackup.Failure, .notABackup)
        }
    }

    func testABackupFromANewerVersionIsRefused() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["format": SettingsBackup.formatName,
                               "version": SettingsBackup.currentVersion + 1],
            format: .xml, options: 0)

        XCTAssertThrowsError(try SettingsBackup.decode(data)) {
            XCTAssertEqual($0 as? SettingsBackup.Failure, .madeByNewerVersion)
        }
    }

    // MARK: - Nothing is lost on the way

    func testTheReplacedSetupCanBeImportedAgain() throws {
        let mine = try makeLocation()
        try makeSetup(at: mine)
        let before = RuleStore(directory: mine.directory).rules

        let report = try restore(try roundTrip(try makeLocation()), into: mine)
        XCTAssertNotEqual(RuleStore(directory: mine.directory).rules.map(\.name), ["Receipts"])

        let safetyCopy = try SettingsBackup.decode(Data(contentsOf: report.safetyCopy))
        _ = try restore(safetyCopy, into: mine)

        XCTAssertEqual(RuleStore(directory: mine.directory).rules, before)
        XCTAssertEqual(FeatureStore(defaults: mine.defaults).enabledIDs,
                       ["file-rules", "trash-cleanup"])
    }

    func testExportRefusesToLeaveOutAFileItCannotRead() throws {
        let location = try makeLocation()
        try Data("{ broken".utf8).write(to: location.rules)

        XCTAssertThrowsError(try SettingsBackup.capture(from: location, launchAtLogin: false,
                                                        appVersion: "test")) {
            XCTAssertEqual($0 as? SettingsBackup.Failure, .unreadable("rules.json"))
        }
    }

    func testImportingOverADamagedFileKeepsACopyOfIt() throws {
        let location = try makeLocation()
        try Data("{ broken".utf8).write(to: location.rules)

        _ = try restore(try roundTrip(try makeLocation()), into: location)

        let kept = try FileManager.default.contentsOfDirectory(atPath: location.backups.path)
        let copy = try XCTUnwrap(kept.first { $0.hasPrefix("Unreadable rules") })
        XCTAssertEqual(try Data(contentsOf: location.backups.appendingPathComponent(copy)),
                       Data("{ broken".utf8))
    }
}
