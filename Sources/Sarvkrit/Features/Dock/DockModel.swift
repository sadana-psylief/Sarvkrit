import AppKit
import Carbon.HIToolbox
import Foundation

/// What can sit on the bar. Raw values are persisted, so renaming one drops that widget on the
/// next launch rather than crashing the file — `DockProfile`'s decoder skips an item it cannot
/// read, and leaves the rest.
enum DockWidgetKind: String, Codable, CaseIterable, Identifiable {
    case editDock
    case clock
    case worldClock
    case pomodoro
    case water
    case progress
    case notes
    case quickNote
    case search
    case downloads
    case appSwitcher
    case shelf
    case clipboard
    case screenshots
    case cpu
    case memory
    case battery
    case network
    case volume
    case output
    case microphone
    case brightness
    case keepAwake
    case emoji
    case colorPicker
    case converter
    case voiceMemo
    case calendar
    case reminders
    case photos
    case mail
    case nowPlaying
    case weather
    case githubNotifications
    case githubReviews
    case githubIssues
    case githubStars
    case linearIssues
    case linearCycle
    case shopifyOrders
    case shopifyRevenue
    case resendEmails
    case dubClicks
    case polarRevenue
    case plausibleVisitors
    case datafastVisitors

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editDock: return "Edit Dock"
        case .clock: return "Clock"
        case .worldClock: return "World Clock"
        case .pomodoro: return "Pomodoro"
        case .water: return "Drink Water"
        case .progress: return "Progress"
        case .notes: return "Notes"
        case .quickNote: return "Quick Note"
        case .search: return "Search"
        case .downloads: return "Downloads"
        case .appSwitcher: return "App Switcher"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .screenshots: return "Screenshots"
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .battery: return "Battery"
        case .network: return "Network"
        case .volume: return "Volume"
        case .output: return "Output"
        case .microphone: return "Microphone"
        case .brightness: return "Brightness"
        case .keepAwake: return "Keep Awake"
        case .emoji: return "Emoji"
        case .colorPicker: return "Color Picker"
        case .converter: return "Converter"
        case .voiceMemo: return "Voice Memo"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .photos: return "Photos"
        case .mail: return "Mail"
        case .nowPlaying: return "Now Playing"
        case .weather: return "Weather"
        case .githubNotifications: return "GitHub Notifications"
        case .githubReviews: return "GitHub Reviews"
        case .githubIssues: return "GitHub Issues"
        case .githubStars: return "GitHub Stars"
        case .linearIssues: return "Linear Issues"
        case .linearCycle: return "Linear Cycle"
        case .shopifyOrders: return "Shopify Orders"
        case .shopifyRevenue: return "Shopify Revenue"
        case .resendEmails: return "Resend"
        case .dubClicks: return "Dub Clicks"
        case .polarRevenue: return "Polar Revenue"
        case .plausibleVisitors: return "Plausible"
        case .datafastVisitors: return "DataFast"
        }
    }

    var symbolName: String {
        switch self {
        case .editDock: return "slider.horizontal.3"
        case .clock, .worldClock: return "clock"
        case .pomodoro: return "timer"
        case .water: return "drop"
        case .progress: return "circle.dashed"
        case .notes, .quickNote: return "note.text"
        case .search: return "magnifyingglass"
        case .downloads: return "arrow.down.circle"
        case .appSwitcher: return "square.grid.3x1.fill"
        case .shelf: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        case .screenshots: return "camera.viewfinder"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .battery: return "battery.100"
        case .network: return "network"
        case .volume: return "speaker.wave.2"
        case .output: return "hifispeaker"
        case .microphone: return "mic"
        case .brightness: return "sun.max"
        case .keepAwake: return "cup.and.saucer"
        case .emoji: return "face.smiling"
        case .colorPicker: return "eyedropper"
        case .converter: return "arrow.left.arrow.right"
        case .voiceMemo: return "waveform"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .photos: return "photo"
        case .mail: return "envelope"
        case .nowPlaying: return "music.note"
        case .weather: return "cloud.sun"
        case .githubNotifications, .githubReviews, .githubIssues, .githubStars: return "chevron.left.forwardslash.chevron.right"
        case .linearIssues, .linearCycle: return "square.stack.3d.up"
        case .shopifyOrders, .shopifyRevenue: return "bag"
        case .resendEmails: return "paperplane"
        case .dubClicks: return "link"
        case .polarRevenue: return "creditcard"
        case .plausibleVisitors, .datafastVisitors: return "chart.bar"
        }
    }

    var libraryGroup: DockLibraryGroup {
        switch self {
        case .editDock, .search, .downloads, .appSwitcher, .shelf, .clipboard, .screenshots:
            return .apps
        case .clock, .worldClock, .pomodoro, .water, .progress, .notes, .quickNote:
            return .focus
        case .cpu, .memory, .battery, .network, .volume, .output, .microphone, .brightness,
             .keepAwake, .emoji, .colorPicker, .converter, .voiceMemo:
            return .controls
        case .calendar, .reminders, .photos, .mail, .nowPlaying:
            return .apple
        case .weather, .githubNotifications, .githubReviews, .githubIssues, .githubStars,
             .linearIssues, .linearCycle, .shopifyOrders, .shopifyRevenue, .resendEmails,
             .dubClicks, .polarRevenue, .plausibleVisitors, .datafastVisitors:
            return .connected
        }
    }

    /// The feature id this widget refuses to fake when that feature is off. Nil means the widget
    /// stands on its own.
    var requiredFeatureID: String? {
        switch self {
        case .shelf: return "shelf"
        case .clipboard: return "clipboard-history"
        case .screenshots: return "screenshot"
        case .cpu, .memory, .battery, .network: return "system-monitor"
        case .volume, .output: return "audio-switcher"
        case .microphone: return "mute-microphone"
        case .brightness: return "displays"
        case .keepAwake: return "keep-awake"
        default: return nil
        }
    }

    var requiredFeatureTitle: String? {
        switch requiredFeatureID {
        case "shelf": return "Shelf"
        case "clipboard-history": return "Clipboard"
        case "screenshot": return "Screenshots"
        case "system-monitor": return "System Monitor"
        case "audio-switcher": return "Audio Devices"
        case "mute-microphone": return "Mute Microphone"
        case "displays": return "Displays"
        case "keep-awake": return "Keep Awake"
        default: return nil
        }
    }

    var account: DockService? {
        switch self {
        case .githubNotifications, .githubReviews, .githubIssues, .githubStars: return .github
        case .linearIssues, .linearCycle: return .linear
        case .shopifyOrders, .shopifyRevenue: return .shopify
        case .resendEmails: return .resend
        case .dubClicks: return .dub
        case .polarRevenue: return .polar
        case .plausibleVisitors: return .plausible
        case .datafastVisitors: return .datafast
        default: return nil
        }
    }

    var opensURL: String? {
        switch self {
        case .githubNotifications, .githubReviews, .githubIssues: return "https://github.com/notifications"
        case .githubStars: return "https://github.com"
        case .linearIssues, .linearCycle: return "https://linear.app"
        case .shopifyOrders, .shopifyRevenue: return "https://admin.shopify.com"
        case .resendEmails: return "https://resend.com/emails"
        case .dubClicks: return "https://dub.co"
        case .polarRevenue: return "https://polar.sh"
        case .plausibleVisitors: return "https://plausible.io"
        case .datafastVisitors: return "https://datafa.st"
        default: return nil
        }
    }
}

enum DockLibraryGroup: String, CaseIterable, Identifiable {
    case apps, focus, controls, apple, connected
    var id: String { rawValue }
    var title: String {
        switch self {
        case .apps: return "Apps & files"
        case .focus: return "Time & focus"
        case .controls: return "Mac controls"
        case .apple: return "Apple"
        case .connected: return "Connected"
        }
    }
}

struct DockWidget: Codable, Equatable, Hashable, Identifiable {
    var id: UUID
    var kind: DockWidgetKind
    var config: DockWidgetConfig

    init(id: UUID = UUID(), kind: DockWidgetKind, config: DockWidgetConfig = DockWidgetConfig()) {
        self.id = id
        self.kind = kind
        self.config = config
    }
}

/// Per-widget settings. Every field is optional on disk so a widget added last year still decodes
/// after a new field appears.
struct DockWidgetConfig: Codable, Equatable, Hashable {
    var timezoneID: String?
    var timezones: [String]
    var note: String
    var goalName: String
    var goalCurrent: Int
    var goalTotal: Int
    var waterMinutes: Int
    var waterLastDone: Date?
    var focusMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var pomodoroPhase: String
    var pomodoroRemaining: TimeInterval
    var pomodoroRunning: Bool
    var pomodoroEndsAt: Date?
    var searchScope: String
    var repo: String
    var city: String
    var useLocation: Bool
    var unitKind: String
    var fromUnit: String
    var toUnit: String
    var fromValue: String
    var hex: String
    var pomodoroCount: Int

    init(
        timezoneID: String? = nil,
        timezones: [String] = ["Europe/London", "America/New_York", "Asia/Tokyo"],
        note: String = "",
        goalName: String = "Goal",
        goalCurrent: Int = 0,
        goalTotal: Int = 10,
        waterMinutes: Int = 60,
        waterLastDone: Date? = nil,
        focusMinutes: Int = 25,
        shortBreakMinutes: Int = 5,
        longBreakMinutes: Int = 15,
        pomodoroPhase: String = "focus",
        pomodoroRemaining: TimeInterval = 25 * 60,
        pomodoroRunning: Bool = false,
        pomodoroEndsAt: Date? = nil,
        searchScope: String = "both",
        repo: String = "",
        city: String = "",
        useLocation: Bool = false,
        unitKind: String = "temperature",
        fromUnit: String = "C",
        toUnit: String = "F",
        fromValue: String = "",
        hex: String = "",
        pomodoroCount: Int = 0
    ) {
        self.timezoneID = timezoneID
        self.timezones = timezones
        self.note = note
        self.goalName = goalName
        self.goalCurrent = goalCurrent
        self.goalTotal = goalTotal
        self.waterMinutes = waterMinutes
        self.waterLastDone = waterLastDone
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.pomodoroPhase = pomodoroPhase
        self.pomodoroRemaining = pomodoroRemaining
        self.pomodoroRunning = pomodoroRunning
        self.pomodoroEndsAt = pomodoroEndsAt
        self.searchScope = searchScope
        self.repo = repo
        self.city = city
        self.useLocation = useLocation
        self.unitKind = unitKind
        self.fromUnit = fromUnit
        self.toUnit = toUnit
        self.fromValue = fromValue
        self.hex = hex
        self.pomodoroCount = pomodoroCount
    }

    private enum CodingKeys: String, CodingKey {
        case timezoneID, timezones, note, goalName, goalCurrent, goalTotal
        case waterMinutes, waterLastDone
        case focusMinutes, shortBreakMinutes, longBreakMinutes
        case pomodoroPhase, pomodoroRemaining, pomodoroRunning, pomodoroEndsAt, pomodoroCount
        case searchScope, repo, city, useLocation
        case unitKind, fromUnit, toUnit, fromValue, hex
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = DockWidgetConfig()
        timezoneID = try container.decodeIfPresent(String.self, forKey: .timezoneID)
        timezones = try container.decodeIfPresent([String].self, forKey: .timezones) ?? fallback.timezones
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? fallback.note
        goalName = try container.decodeIfPresent(String.self, forKey: .goalName) ?? fallback.goalName
        goalCurrent = try container.decodeIfPresent(Int.self, forKey: .goalCurrent) ?? fallback.goalCurrent
        goalTotal = try container.decodeIfPresent(Int.self, forKey: .goalTotal) ?? fallback.goalTotal
        waterMinutes = try container.decodeIfPresent(Int.self, forKey: .waterMinutes) ?? fallback.waterMinutes
        waterLastDone = try container.decodeIfPresent(Date.self, forKey: .waterLastDone)
        focusMinutes = try container.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? fallback.focusMinutes
        shortBreakMinutes = try container.decodeIfPresent(Int.self, forKey: .shortBreakMinutes) ?? fallback.shortBreakMinutes
        longBreakMinutes = try container.decodeIfPresent(Int.self, forKey: .longBreakMinutes) ?? fallback.longBreakMinutes
        pomodoroPhase = try container.decodeIfPresent(String.self, forKey: .pomodoroPhase) ?? fallback.pomodoroPhase
        pomodoroRemaining = try container.decodeIfPresent(TimeInterval.self, forKey: .pomodoroRemaining) ?? fallback.pomodoroRemaining
        pomodoroRunning = try container.decodeIfPresent(Bool.self, forKey: .pomodoroRunning) ?? false
        pomodoroEndsAt = try container.decodeIfPresent(Date.self, forKey: .pomodoroEndsAt)
        searchScope = try container.decodeIfPresent(String.self, forKey: .searchScope) ?? fallback.searchScope
        repo = try container.decodeIfPresent(String.self, forKey: .repo) ?? ""
        city = try container.decodeIfPresent(String.self, forKey: .city) ?? ""
        useLocation = try container.decodeIfPresent(Bool.self, forKey: .useLocation) ?? false
        unitKind = try container.decodeIfPresent(String.self, forKey: .unitKind) ?? fallback.unitKind
        fromUnit = try container.decodeIfPresent(String.self, forKey: .fromUnit) ?? fallback.fromUnit
        toUnit = try container.decodeIfPresent(String.self, forKey: .toUnit) ?? fallback.toUnit
        fromValue = try container.decodeIfPresent(String.self, forKey: .fromValue) ?? ""
        hex = try container.decodeIfPresent(String.self, forKey: .hex) ?? ""
        pomodoroCount = try container.decodeIfPresent(Int.self, forKey: .pomodoroCount) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(timezoneID, forKey: .timezoneID)
        try container.encode(timezones, forKey: .timezones)
        try container.encode(note, forKey: .note)
        try container.encode(goalName, forKey: .goalName)
        try container.encode(goalCurrent, forKey: .goalCurrent)
        try container.encode(goalTotal, forKey: .goalTotal)
        try container.encode(waterMinutes, forKey: .waterMinutes)
        try container.encodeIfPresent(waterLastDone, forKey: .waterLastDone)
        try container.encode(focusMinutes, forKey: .focusMinutes)
        try container.encode(shortBreakMinutes, forKey: .shortBreakMinutes)
        try container.encode(longBreakMinutes, forKey: .longBreakMinutes)
        try container.encode(pomodoroPhase, forKey: .pomodoroPhase)
        try container.encode(pomodoroRemaining, forKey: .pomodoroRemaining)
        try container.encode(pomodoroRunning, forKey: .pomodoroRunning)
        try container.encodeIfPresent(pomodoroEndsAt, forKey: .pomodoroEndsAt)
        try container.encode(searchScope, forKey: .searchScope)
        try container.encode(repo, forKey: .repo)
        try container.encode(city, forKey: .city)
        try container.encode(useLocation, forKey: .useLocation)
        try container.encode(unitKind, forKey: .unitKind)
        try container.encode(fromUnit, forKey: .fromUnit)
        try container.encode(toUnit, forKey: .toUnit)
        try container.encode(fromValue, forKey: .fromValue)
        try container.encode(hex, forKey: .hex)
        try container.encode(pomodoroCount, forKey: .pomodoroCount)
    }
}

enum DockItemKind: Codable, Equatable, Hashable {
    case widget(DockWidget)
    case app(path: String)
    case folder(path: String)
    case file(path: String)
    case bookmark(title: String, url: String)
    case separator

    var spokenName: String {
        switch self {
        case .widget(let widget): return widget.kind.title
        case .app(let path): return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        case .folder(let path): return URL(fileURLWithPath: path).lastPathComponent
        case .file(let path): return URL(fileURLWithPath: path).lastPathComponent
        case .bookmark(let title, _): return title
        case .separator: return "Separator"
        }
    }
}

struct DockItem: Codable, Equatable, Hashable, Identifiable {
    var id: UUID
    var kind: DockItemKind

    init(id: UUID = UUID(), kind: DockItemKind) {
        self.id = id
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey { case id, kind }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decode(DockItemKind.self, forKey: .kind)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
    }
}

struct DockProfile: Codable, Equatable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var items: [DockItem]
    var edge: DockEdge
    var size: DockSize
    var corner: DockCornerStyle
    var display: DockDisplayChoice
    var namedDisplayID: String?
    var aboveWindows: Bool
    var stackRows: Bool
    var showNames: Bool
    var autoHide: Bool
    var tintHue: Double?
    var wallpaper: DockWallpaperChoice

    init(
        id: UUID = UUID(),
        name: String,
        items: [DockItem],
        edge: DockEdge = .bottom,
        size: DockSize = .regular,
        corner: DockCornerStyle = .pill,
        display: DockDisplayChoice = .menuBar,
        namedDisplayID: String? = nil,
        aboveWindows: Bool = true,
        stackRows: Bool = false,
        showNames: Bool = false,
        autoHide: Bool = false,
        tintHue: Double? = nil,
        wallpaper: DockWallpaperChoice = .none
    ) {
        self.id = id
        self.name = name
        self.items = items
        self.edge = edge
        self.size = size
        self.corner = corner
        self.display = display
        self.namedDisplayID = namedDisplayID
        self.aboveWindows = aboveWindows
        self.stackRows = stackRows
        self.showNames = showNames
        self.autoHide = autoHide
        self.tintHue = tintHue
        self.wallpaper = wallpaper
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, items, edge, size, corner, display, namedDisplayID
        case aboveWindows, stackRows, showNames, autoHide, tintHue, wallpaper
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Main"
        items = Self.decodeItems(from: container)
        edge = try container.decodeIfPresent(DockEdge.self, forKey: .edge) ?? .bottom
        size = try container.decodeIfPresent(DockSize.self, forKey: .size) ?? .regular
        corner = try container.decodeIfPresent(DockCornerStyle.self, forKey: .corner) ?? .pill
        display = try container.decodeIfPresent(DockDisplayChoice.self, forKey: .display) ?? .menuBar
        namedDisplayID = try container.decodeIfPresent(String.self, forKey: .namedDisplayID)
        aboveWindows = try container.decodeIfPresent(Bool.self, forKey: .aboveWindows) ?? true
        stackRows = try container.decodeIfPresent(Bool.self, forKey: .stackRows) ?? false
        showNames = try container.decodeIfPresent(Bool.self, forKey: .showNames) ?? false
        autoHide = try container.decodeIfPresent(Bool.self, forKey: .autoHide) ?? false
        tintHue = try container.decodeIfPresent(Double.self, forKey: .tintHue)
        wallpaper = try container.decodeIfPresent(DockWallpaperChoice.self, forKey: .wallpaper) ?? .none
    }

    /// One bad item must not throw away the profile. A widget kind this build doesn't know is
    /// skipped; everything else stays.
    private static func decodeItems(from container: KeyedDecodingContainer<CodingKeys>) -> [DockItem] {
        guard var nested = try? container.nestedUnkeyedContainer(forKey: .items) else { return [] }
        var items: [DockItem] = []
        while !nested.isAtEnd {
            if let item = try? nested.decode(DockItem.self) {
                items.append(item)
            } else {
                _ = try? nested.decode(DiscardedJSON.self)
            }
        }
        return items
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(items, forKey: .items)
        try container.encode(edge, forKey: .edge)
        try container.encode(size, forKey: .size)
        try container.encode(corner, forKey: .corner)
        try container.encode(display, forKey: .display)
        try container.encodeIfPresent(namedDisplayID, forKey: .namedDisplayID)
        try container.encode(aboveWindows, forKey: .aboveWindows)
        try container.encode(stackRows, forKey: .stackRows)
        try container.encode(showNames, forKey: .showNames)
        try container.encode(autoHide, forKey: .autoHide)
        try container.encodeIfPresent(tintHue, forKey: .tintHue)
        try container.encode(wallpaper, forKey: .wallpaper)
    }
}

/// Swallows one JSON value so a failed item doesn't stall the unkeyed container.
private struct DiscardedJSON: Decodable {
    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(DiscardedJSON.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: DynamicCodingKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(DiscardedJSON.self, forKey: key)
            }
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { return }
        if let _ = try? single.decode(Bool.self) { return }
        if let _ = try? single.decode(Double.self) { return }
        if let _ = try? single.decode(String.self) { return }
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}

struct DockDocument: Codable, Equatable {
    var profiles: [DockProfile]
    var activeProfileID: UUID
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultKeyCode: UInt32 = 50
    static var defaultModifiers: UInt32 { UInt32(controlKey | optionKey) }

    var activeProfile: DockProfile {
        profiles.first { $0.id == activeProfileID } ?? profiles[0]
    }

    static func starter() -> DockDocument {
        let profile = DockProfile(
            name: "Main",
            items: [
                DockItem(kind: .widget(DockWidget(kind: .clock))),
                DockItem(kind: .widget(DockWidget(kind: .editDock))),
            ]
        )
        return DockDocument(
            profiles: [profile],
            activeProfileID: profile.id,
            keyCode: defaultKeyCode,
            carbonModifiers: defaultModifiers
        )
    }

    static func empty() -> DockDocument {
        let profile = DockProfile(name: "Main", items: [])
        return DockDocument(
            profiles: [profile],
            activeProfileID: profile.id,
            keyCode: defaultKeyCode,
            carbonModifiers: defaultModifiers
        )
    }

    init(profiles: [DockProfile], activeProfileID: UUID, keyCode: UInt32, carbonModifiers: UInt32) {
        self.profiles = profiles
        self.activeProfileID = activeProfileID
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    private enum CodingKeys: String, CodingKey {
        case profiles, activeProfileID, keyCode, carbonModifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try container.decode([DockProfile].self, forKey: .profiles)
        profiles = decoded.isEmpty ? DockDocument.empty().profiles : decoded
        let fallback = profiles[0].id
        var resolved = try container.decodeIfPresent(UUID.self, forKey: .activeProfileID) ?? fallback
        if !profiles.contains(where: { $0.id == resolved }) {
            resolved = fallback
        }
        activeProfileID = resolved
        keyCode = try container.decodeIfPresent(UInt32.self, forKey: .keyCode) ?? Self.defaultKeyCode
        carbonModifiers = try container.decodeIfPresent(UInt32.self, forKey: .carbonModifiers) ?? Self.defaultModifiers
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(activeProfileID, forKey: .activeProfileID)
        try container.encode(keyCode, forKey: .keyCode)
        try container.encode(carbonModifiers, forKey: .carbonModifiers)
    }
}

enum DockShortcutDisplay {
    static func string(keyCode: UInt32, carbonModifiers: UInt32) -> String {
        var result = ""
        if carbonModifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        if keyCode == 50 { return result + "`" }
        return result + WindowShortcut.keyName(Int64(keyCode))
    }

    static func carbon(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        return mask
    }
}
