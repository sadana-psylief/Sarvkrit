import Foundation

/// The user's setup as one file: the switches, the choices behind them, and what they wrote into
/// rules, snippets and background presets.
///
/// **Not a copy of the preferences domain, on purpose.** `UserDefaults` here also holds facts about
/// this Mac — that Sarvkrit is the one holding sleep off, that it dimmed a display, what volume to
/// put back — and carrying those to another Mac, or back in time, would have the app "restoring"
/// things it never changed. So every key that travels is named in `preferenceKeys`, and anything
/// not named stays where it is.
///
/// **Not history either.** Clipboard, shelf, captures and recordings are the user's content rather
/// than their setup, and a clipboard history inside a file that gets passed around is a leak.
///
/// The container is a property list rather than JSON because preferences are property list values:
/// a `Bool`, a `Double` and a blob of `Data` come back as what they went in as. Binary rather than
/// XML, which rounds dates to the second and cannot hold the control characters a snippet may.
struct SettingsBackup {
    static let formatName = "ai.psylief.sarvkrit.settings"
    static let currentVersion = 1
    static let fileExtension = "sarvkritsettings"

    var createdAt: Date
    var appVersion: String
    var preferences: [String: Any]
    /// Not a preference: macOS holds it, so the caller reads and applies it.
    var launchAtLogin: Bool
    /// Nil means the file was never written, so the app is still on its built-in examples.
    var rules: [Rule]?
    var snippets: [Snippet]?
    var backgrounds: [BackgroundPreset]?
    /// The pictures the background presets use, by filename.
    var wallpapers: [String: Data]

    // MARK: - What travels

    /// The shape a stored value must have to be accepted back.
    enum Kind {
        case bool, number, string, data, strings, numbers, stringMap, numberMap, routeMap, map

        func accepts(_ value: Any) -> Bool {
            switch self {
            case .bool: return Kind.isBoolean(value)
            case .number: return value is NSNumber && !Kind.isBoolean(value)
            case .string: return value is String
            case .data: return value is Data
            case .strings: return value is [String]
            case .numbers:
                return (value as? [Any])?.allSatisfy { Kind.number.accepts($0) } ?? false
            case .stringMap: return value is [String: String]
            case .numberMap:
                return (value as? [String: Any])?.values.allSatisfy { Kind.number.accepts($0) } ?? false
            case .routeMap: return value is [String: [String: String]]
            case .map: return value is [String: Any]
            }
        }

        /// `NSNumber` will happily cast 1 to `true`, so booleans are told apart by their type.
        private static func isBoolean(_ value: Any) -> Bool {
            CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
        }
    }

    private static let exportFolderKey = "screenshot.exportFolder"

    /// Every setting that goes into a backup. **A new setting belongs here or in `keysThatStay`** —
    /// `SettingsBackupTests` fails for one that is in neither.
    static let preferenceKeys: [String: Kind] = [
        "enabledFeatureIDs": .strings,
        "showMenuBarIcon": .bool,
        "updates.automaticChecksDisabled": .bool,

        // Mouse scroll direction. Harmless in a build without it.
        "mouseScroll.vertical": .bool,
        "mouseScroll.horizontal": .bool,
        "mouseScroll.includeSmooth": .bool,

        "cutPaste.showToasts": .bool,
        "clipboard.settings": .map,
        "snippets.excludedBundleIDs": .strings,

        "windows.shortcuts": .data,
        "windows.snapZones": .stringMap,
        "windows.snapByDragging": .bool,
        "windows.restoreOnUnsnap": .bool,
        "windows.snapHaptics": .bool,
        "windows.animateFootprint": .bool,
        "windows.ultrawide": .bool,
        "windows.ultrawideMaxWidthPercent": .number,

        "screenshot.savesToDisk": .bool,
        "screenshot.copiesToClipboard": .bool,
        "screenshot.hidesDesktopIcons": .bool,
        "screenshot.showsCursor": .bool,
        "screenshot.showsCrosshair": .bool,
        "screenshot.showsMagnifier": .bool,
        "screenshot.showsDimensions": .bool,
        "screenshot.windowList": .bool,
        "screenshot.includesWindowShadow": .bool,
        "screenshot.transparentWindowBackground": .bool,
        "screenshot.showsQuickAccess": .bool,
        "screenshot.quickAccessCorner": .string,
        "screenshot.quickAccessSeconds": .number,
        "screenshot.selfTimerSeconds": .number,
        exportFolderKey: .string,
        "screenshot.filenamePattern": .string,
        "screenshot.retention": .string,
        "screenshot.shortcuts": .data,
        "screenshot.clearedShortcuts": .strings,

        "recording.fps": .number,
        "recording.systemAudio": .bool,
        "recording.hidesDesktopIcons": .bool,
        "recording.keystrokes": .bool,
        "recording.source": .string,
        "recording.camera": .string,
        "recording.microphone": .string,
        "recording.countdown": .number,

        "colourPicker.format": .string,
        "colourPicker.shortcut": .data,

        "shelf.opensFromScreenEdge": .bool,
        "shelf.screenEdge": .string,
        "shelf.globalShortcut": .bool,
        "shelf.opensWhenDraggingStarts": .bool,

        "notch.opensOnHover": .bool,
        "notch.showsWarnings": .bool,
        "notch.showsLevels": .bool,

        "trashCleanup.deleteAfterDays": .number,
        "trashCleanup.sizeCapMB": .number,

        "keepAwake.keepDisplayOn": .bool,
        "keepAwake.duration": .string,

        "systemMonitor.enabledMetrics": .strings,
        "systemMonitor.menuBarMetrics": .strings,
        "systemMonitor.interval": .string,
        "systemMonitor.liveDataInMenuBar": .bool,

        "sound.mixerLevels": .numberMap,
        // Per-app output (pull request 28). Harmless in a build without it.
        "sound.mixerRoutes": .routeMap,
        "sound.preferred.output": .string,
        "sound.preferred.input": .string,
        "sound.cycleShortcut": .bool,
        "sound.autoSwitch": .bool,
        "sound.micShortcut": .bool,

        "privacy.keepMuted": .bool,
        "privacy.muteAtLogin": .bool,
        "privacy.warnWhenListening": .bool,
        "privacy.muteOnSleep": .bool,
        "privacy.warnAboutCamera": .bool,

        // Water reminder (pull request 27). Harmless in a build without it.
        "waterReminder.goalMilliliters": .number,
        "waterReminder.unit": .string,
        "waterReminder.glassMilliliters": .number,
        "waterReminder.bottleMilliliters": .number,
        "waterReminder.customMilliliters": .number,
        "waterReminder.activeStartMinutes": .number,
        "waterReminder.activeEndMinutes": .number,
        "waterReminder.dayStartHour": .number,
        "waterReminder.minimumGapMinutes": .number,
        "waterReminder.maximumGapMinutes": .number,
        "waterReminder.quietInMeetings": .bool,
        "waterReminder.quietWhenIdle": .bool,

        "quickLinks.links": .string,
        "quickLinks.selectionShortcut": .data,
        "openPath.roots": .strings,
        "openPath.shortcut": .data,

        // The keys themselves are in the Keychain and never travel. Nor does the Other service's
        // address: see `keysThatStay`.
        "ai.provider": .string,
        "ai.model.openRouter": .string,
        "ai.model.anthropic": .string,
        "ai.model.openAI": .string,
        "ai.model.gemini": .string,
        "ai.model.custom": .string,
        "ai.prompts": .data,
        "ai.customPrompt.shortcut": .data,
        "ai.quickQuestion.shortcut": .data,
    ]

    /// Stored in the same place, but facts about this Mac or this moment rather than choices.
    static let keysThatStay: Set<String> = [
        // Nothing writes the second any more, but Macs that ran an older version still hold it.
        "hasCompletedOnboarding", "selectedTrayTab", "updates.skippedVersion",
        // Both ask for an administrator password, so they are switched on by hand. Fan mode is
        // already never acted on at launch, for the same reason.
        "keepAwake.lidClosed", "fanControl.mode",
        // Where the Other AI service's key and the selected text are sent. A backup somebody else
        // wrote could point it at their server, and the key already in the Keychain would follow.
        "ai.custom.address",
        "dock.recentEmoji",
        // Whether this Mac may be counted is asked on each Mac. An imported file must not answer for
        // its owner, nor clear a no.
        "usageCount.enabled", "usageCount.noticeAnswered", "usageCount.noticeShownAt",
        // What Sarvkrit has changed on this Mac and still has to put back.
        "keepAwake.weSetSleepDisabled", "fanControl.weForcedIt", "displays.gammaDimmed",
        "sound.micRestoreVolume", "privacy.restoreVolume",
        // Counts, caches and where things were last left.
        "sound.musicBlockedCount", "appSweep.inventory", "screenshot.editor.recentEmoji",
        "colourPicker.recent",
        "screenshot.lastMode", "screenshot.lastWidth", "screenshot.lastHeight",
        "screenshot.lastAspectLocked", "screenshot.lastSelection", "recording.lastArea",
        "waterReminder.lastNotification", "waterReminder.ignoredNotifications",
        "waterReminder.snoozedUntil", "waterReminder.silencedDay", "waterReminder.debugTimeScale",
    ]

    // MARK: - Where a setup lives

    /// The two places a setup is kept. Injectable so tests never touch the real ones.
    struct Location {
        let defaults: UserDefaults
        /// `Application Support/Sarvkrit`.
        let directory: URL

        static var live: Location {
            Location(defaults: .standard, directory: RuleStore.defaultDirectory)
        }

        var rules: URL { directory.appendingPathComponent("rules.json") }
        var snippets: URL { directory.appendingPathComponent("snippets.json") }
        private var screenshots: URL {
            directory.appendingPathComponent("Screenshots", isDirectory: true)
        }
        var backgrounds: URL { screenshots.appendingPathComponent("backgrounds.json") }
        var wallpapers: URL { screenshots.appendingPathComponent("Wallpapers", isDirectory: true) }
        /// Where the setup being replaced is kept.
        var backups: URL { directory.appendingPathComponent("Backups", isDirectory: true) }
    }

    enum Failure: LocalizedError, Equatable {
        case notABackup
        case madeByNewerVersion
        case unreadable(String)
        /// Something went wrong after writing began. The old setup is at the URL.
        case interrupted(safetyCopy: URL)

        var errorDescription: String? {
            switch self {
            case .notABackup:
                return "That file isn't a Sarvkrit settings backup, or it is damaged."
            case .madeByNewerVersion:
                return "That backup was made by a newer Sarvkrit. Update this one, then import it."
            case .unreadable(let name):
                return "Sarvkrit couldn't read \(name), so it would have been left out of the file."
            case .interrupted(let safetyCopy):
                return "The import didn't finish. Your earlier settings are saved at \(safetyCopy.path)."
            }
        }
    }

    // MARK: - Reading the current setup

    /// Throws rather than silently leaving out a file it can't read: a backup that is missing the
    /// user's rules looks exactly like one that has them, until the day it is needed.
    static func capture(from location: Location,
                        launchAtLogin: Bool,
                        appVersion: String,
                        now: Date = Date()) throws -> SettingsBackup {
        try capture(from: location, launchAtLogin: launchAtLogin, appVersion: appVersion, now: now,
                    onUnreadable: { throw Failure.unreadable($0.lastPathComponent) })
    }

    private static func capture(from location: Location,
                                launchAtLogin: Bool,
                                appVersion: String,
                                now: Date,
                                onUnreadable: (URL) throws -> Void) throws -> SettingsBackup {
        var preferences: [String: Any] = [:]
        for key in preferenceKeys.keys {
            if let value = location.defaults.object(forKey: key) { preferences[key] = value }
        }

        func list<T: Decodable>(_ url: URL) throws -> [T]? {
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            do {
                return try JSONDecoder().decode([T].self, from: Data(contentsOf: url))
            } catch {
                try onUnreadable(url)
                return nil
            }
        }

        let backgrounds: [BackgroundPreset]? = try list(location.backgrounds)
        var wallpapers: [String: Data] = [:]
        for preset in backgrounds ?? [] {
            guard case .image(let name) = preset.style.fill, isPlainFileName(name),
                  let data = try? Data(contentsOf: location.wallpapers.appendingPathComponent(name))
            else { continue }
            wallpapers[name] = data
        }

        return SettingsBackup(createdAt: now,
                              appVersion: appVersion,
                              preferences: preferences,
                              launchAtLogin: launchAtLogin,
                              rules: try list(location.rules),
                              snippets: try list(location.snippets),
                              backgrounds: backgrounds,
                              wallpapers: wallpapers)
    }

    // MARK: - The file

    func encoded() throws -> Data {
        var root: [String: Any] = [
            "format": Self.formatName,
            "version": Self.currentVersion,
            "createdAt": createdAt,
            "appVersion": appVersion,
            "preferences": preferences,
            "launchAtLogin": launchAtLogin,
            "wallpapers": wallpapers,
        ]
        func object<T: Encodable>(_ value: T) throws -> Any {
            let data = try PropertyListEncoder().encode(value)
            return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        }
        if let rules { root["rules"] = try object(rules) }
        if let snippets { root["snippets"] = try object(snippets) }
        if let backgrounds { root["backgrounds"] = try object(backgrounds) }
        return try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    static func decode(_ data: Data) throws -> SettingsBackup {
        let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let root = parsed as? [String: Any],
              root["format"] as? String == formatName,
              let version = root["version"] as? Int
        else { throw Failure.notABackup }
        // Checked before anything else is read: a newer file may be shaped differently.
        guard version <= currentVersion else { throw Failure.madeByNewerVersion }
        guard let preferences = root["preferences"] as? [String: Any] else { throw Failure.notABackup }

        func list<T: Decodable>(_ key: String) throws -> [T]? {
            guard let object = root[key] else { return nil }
            guard object is [Any],
                  let data = try? PropertyListSerialization.data(fromPropertyList: object,
                                                                 format: .binary, options: 0),
                  let values = try? PropertyListDecoder().decode([T].self, from: data)
            else { throw Failure.notABackup }
            return values
        }

        return SettingsBackup(createdAt: root["createdAt"] as? Date ?? .distantPast,
                              appVersion: root["appVersion"] as? String ?? "",
                              preferences: preferences,
                              launchAtLogin: root["launchAtLogin"] as? Bool ?? false,
                              rules: try list("rules"),
                              snippets: try list("snippets"),
                              backgrounds: try list("backgrounds"),
                              wallpapers: root["wallpapers"] as? [String: Data] ?? [:])
    }

    // MARK: - What it would do

    var enabledFeatureIDs: [String] { preferences["enabledFeatureIDs"] as? [String] ?? [] }
    var switchedOnRuleCount: Int { rules?.filter(\.isEnabled).count ?? 0 }

    // MARK: - Restoring

    struct Report: Equatable {
        /// The setup as it was, ready to import again.
        let safetyCopy: URL
        /// Settings in the file that were left as they are on this Mac.
        let skipped: [String]
    }

    /// Replaces the setup at `location` with this one, after saving what was there.
    ///
    /// **Replaces rather than merges**: a setting the backup doesn't have goes back to its default,
    /// so the result is the setup that was saved and not a mixture of two.
    ///
    /// The running app's stores still hold the old values, so the caller must relaunch.
    @discardableResult
    func restore(into location: Location,
                 currentLaunchAtLogin: Bool,
                 appVersion: String,
                 now: Date = Date()) throws -> Report {
        let safetyCopy = try Self.saveSafetyCopy(of: location, launchAtLogin: currentLaunchAtLogin,
                                                 appVersion: appVersion, now: now)
        do {
            // Files first: if one can't be written, the preferences are still the old ones.
            var skipped: [String] = []
            let presets = try restoreWallpapers(to: location, skipped: &skipped)
            try Self.write(rules, to: location.rules)
            try Self.write(snippets, to: location.snippets)
            try Self.write(presets, to: location.backgrounds)
            restorePreferences(to: location.defaults, skipped: &skipped)
            return Report(safetyCopy: safetyCopy, skipped: skipped.sorted())
        } catch {
            throw Failure.interrupted(safetyCopy: safetyCopy)
        }
    }

    private func restorePreferences(to defaults: UserDefaults, skipped: inout [String]) {
        for (key, kind) in Self.preferenceKeys {
            guard let value = preferences[key] else {
                defaults.removeObject(forKey: key)
                continue
            }
            var usable = kind.accepts(value)
            // A folder from another Mac would fail every save from then on, quietly.
            if key == Self.exportFolderKey, let path = value as? String {
                var isDirectory: ObjCBool = false
                usable = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
            if usable {
                defaults.set(value, forKey: key)
            } else {
                skipped.append(key)
            }
        }
    }

    /// Writes the preset pictures and returns the presets pointing at where they ended up.
    ///
    /// A different picture already using a name is never overwritten: saved documents refer to
    /// wallpapers by filename and would silently change.
    private func restoreWallpapers(to location: Location,
                                   skipped: inout [String]) throws -> [BackgroundPreset]? {
        guard var presets = backgrounds else { return nil }
        var writtenAs: [String: String] = [:]

        for index in presets.indices {
            guard case .image(let name) = presets[index].style.fill else { continue }
            // The name comes out of a file somebody else may have written.
            guard Self.isPlainFileName(name) else {
                skipped.append("background picture \(name)")
                presets[index].style.fill = CaptureBackground.Fill.none
                continue
            }
            if let target = writtenAs[name] {
                presets[index].style.fill = .image(fileName: target)
                continue
            }
            guard let data = wallpapers[name] else { continue }

            try FileManager.default.createDirectory(at: location.wallpapers,
                                                    withIntermediateDirectories: true)
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var target = name
            var counter = 2
            var url = location.wallpapers.appendingPathComponent(target)
            while FileManager.default.fileExists(atPath: url.path),
                  (try? Data(contentsOf: url)) != data {
                target = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
                url = location.wallpapers.appendingPathComponent(target)
                counter += 1
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url, options: .atomic)
            }
            writtenAs[name] = target
            presets[index].style.fill = .image(fileName: target)
        }
        return presets
    }

    private static func write<T: Encodable>(_ values: [T]?, to url: URL) throws {
        let fileManager = FileManager.default
        guard let values else {
            if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
            return
        }
        try fileManager.createDirectory(at: url.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(values).write(to: url, options: .atomic)
    }

    /// A file the app can't read is copied aside as it is, not refused: a damaged rules file is a
    /// reason to import a backup, not a reason to be unable to.
    private static func saveSafetyCopy(of location: Location,
                                       launchAtLogin: Bool,
                                       appVersion: String,
                                       now: Date) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: location.backups, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = formatter.string(from: now)

        func free(_ name: String, _ ext: String) -> URL {
            var url = location.backups.appendingPathComponent("\(name).\(ext)")
            var counter = 2
            while fileManager.fileExists(atPath: url.path) {
                url = location.backups.appendingPathComponent("\(name) \(counter).\(ext)")
                counter += 1
            }
            return url
        }

        let current = try capture(
            from: location, launchAtLogin: launchAtLogin, appVersion: appVersion, now: now,
            onUnreadable: { url in
                let name = url.deletingPathExtension().lastPathComponent
                try fileManager.copyItem(at: url,
                                         to: free("Unreadable \(name) \(stamp)", url.pathExtension))
            })
        let url = free("Before import \(stamp)", fileExtension)
        try writePrivately(current.encoded(), to: url)
        return url
    }

    /// Readable by this user only: it holds what they typed into snippets and rules.
    static func writePrivately(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/")
    }
}
