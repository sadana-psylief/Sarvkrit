import AppIntents
import Foundation

/// One of Sarvkrit's features, as the Shortcuts app lists it.
struct FeatureEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Sarvkrit Feature"
    static var defaultQuery = FeatureEntityQuery()

    let id: String
    let title: String
    let symbolName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", image: .init(systemName: symbolName))
    }

    init(_ feature: Feature) {
        id = feature.id
        title = feature.title
        symbolName = feature.symbolName
    }
}

struct FeatureEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [FeatureEntity] {
        AppState.shared.features.filter { identifiers.contains($0.id) }.map(FeatureEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [FeatureEntity] {
        AppState.shared.features.map(FeatureEntity.init)
    }
}

/// Somewhere the Mac can play sound.
struct AudioOutputEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Audio Output"
    static var defaultQuery = AudioOutputQuery()

    /// The device's uid. Its `AudioObjectID` changes when it reconnects, so a saved shortcut would
    /// end up pointing at something else.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ device: AudioDevice) {
        id = device.uid
        name = device.name
    }
}

struct AudioOutputQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AudioOutputEntity] {
        await Self.outputs().filter { identifiers.contains($0.uid) }.map(AudioOutputEntity.init)
    }

    func suggestedEntities() async throws -> [AudioOutputEntity] {
        await Self.outputs().map(AudioOutputEntity.init)
    }

    /// Off the main thread: Core Audio can make a caller wait.
    static func outputs() async -> [AudioDevice] {
        await Task.detached { AudioDeviceList.selectable(from: AudioSystem.devices(), kind: .output) }.value
    }
}

/// What to do to a switch.
enum SwitchOperation: String, AppEnum {
    case turnOn, turnOff, toggle

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Operation"
    static var caseDisplayRepresentations: [SwitchOperation: DisplayRepresentation] = [
        .turnOn: "Turn On",
        .turnOff: "Turn Off",
        .toggle: "Toggle",
    ]

    func applied(to current: Bool) -> Bool {
        switch self {
        case .turnOn: return true
        case .turnOff: return false
        case .toggle: return !current
        }
    }
}

enum MuteOperation: String, AppEnum {
    case mute, unmute, toggle

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Operation"
    static var caseDisplayRepresentations: [MuteOperation: DisplayRepresentation] = [
        .mute: "Mute",
        .unmute: "Unmute",
        .toggle: "Toggle",
    ]

    /// Nil asks for the opposite of whatever the device is doing now.
    var muted: Bool? {
        switch self {
        case .mute: return true
        case .unmute: return false
        case .toggle: return nil
        }
    }
}

extension KeepAwakeDuration: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Duration"
    static var caseDisplayRepresentations: [KeepAwakeDuration: DisplayRepresentation] = [
        .indefinite: "Until I turn it off",
        .thirtyMinutes: "30 minutes",
        .oneHour: "1 hour",
        .twoHours: "2 hours",
        .fourHours: "4 hours",
    ]
}

enum ScreenshotMode: String, AppEnum {
    case area, window, fullscreen, scrolling, text, allInOne

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Screenshot"
    static var caseDisplayRepresentations: [ScreenshotMode: DisplayRepresentation] = [
        .area: "Area",
        .window: "Window",
        .fullscreen: "Whole screen",
        .scrolling: "Scrolling",
        .text: "Copy text from screen",
        .allInOne: "All-In-One",
    ]

    var action: ScreenshotAction {
        switch self {
        case .area: return .area
        case .window: return .window
        case .fullscreen: return .fullscreen
        case .scrolling: return .scrolling
        case .text: return .textRecognition
        case .allInOne: return .allInOne
        }
    }
}

enum AutomationError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case message(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .message(let text): return "\(text)"
        }
    }
}
