import AppIntents
import Foundation

/// Sarvkrit's features, for the Shortcuts app.
///
/// Three rules hold for all of them. **An action says so when it didn't work**, because a shortcut
/// can run with nobody watching. **None of them asks for a password**: the prompt would hold
/// everything up with nobody there to answer, so those steps are refused with a reason. And **an
/// action never switches its feature on for you**, except the one whose job that is: something you
/// turned off stays off.
enum Automation {
    /// The feature an action drives, or the reason it can't run.
    @MainActor
    static func ready<T: Feature>(_ type: T.Type, in app: AppState) throws -> T {
        guard let feature = app.features.compactMap({ $0 as? T }).first else {
            throw AutomationError.message("This copy of Sarvkrit doesn't have that feature.")
        }
        guard app.isEnabled(feature) else {
            throw AutomationError.message("\(feature.title) is turned off in Sarvkrit.")
        }
        try checkNotBlocked(feature, in: app)
        return feature
    }

    @MainActor
    static func checkNotBlocked(_ feature: Feature, in app: AppState) throws {
        guard app.isBlocked(feature) else { return }
        let needed = app.blockingRequirement(for: feature)?.title ?? "a permission"
        throw AutomationError.message(
            "\(feature.title) is on but can't work yet. It needs \(needed), in System Settings.")
    }

    /// Returns whether the feature is on afterwards.
    @MainActor
    static func set(_ operation: SwitchOperation, featureID: String, in app: AppState) throws -> Bool {
        guard let feature = app.feature(withID: featureID) else {
            throw AutomationError.message("This copy of Sarvkrit doesn't have that feature.")
        }
        let wanted = operation.applied(to: app.isEnabled(feature))
        if wanted != app.isEnabled(feature) {
            try checkNoPassword(feature)
            app.setEnabled(feature, wanted)
        }
        if wanted { try checkNotBlocked(feature, in: app) }
        return wanted
    }

    @MainActor
    static func keepAwake(for duration: KeepAwakeDuration?, in app: AppState) throws {
        guard let feature = app.features.compactMap({ $0 as? KeepAwakeFeature }).first else {
            throw AutomationError.message("This copy of Sarvkrit doesn't have that feature.")
        }
        // Even while it is running: the lid setting keeps its own deadline, set when the password
        // was given, so a longer time would hold only while the lid is open.
        try checkNoPassword(feature)
        let duration = duration ?? feature.duration
        if app.isEnabled(feature) {
            feature.restart(for: duration)
        } else {
            feature.duration = duration
            app.setEnabled(feature, true)
        }
    }

    private static func checkNoPassword(_ feature: Feature) throws {
        guard let keepAwake = feature as? KeepAwakeFeature, keepAwake.switchingAsksForPassword
        else { return }
        throw AutomationError.message(
            "Keep Awake is set to keep going with the lid closed, which needs your password. "
            + "Switch it in Sarvkrit instead.")
    }

    /// The largest single drink an action will log. Anything above it is a wrong unit.
    static let largestDrink = 5_000

    /// Returns the total for today, in millilitres. Works with the reminders switched off, as the
    /// buttons in the menu bar do.
    @MainActor
    static func logWater(milliliters: Double?, in app: AppState) throws -> WaterReminderFeature {
        guard let feature = app.features.compactMap({ $0 as? WaterReminderFeature }).first else {
            throw AutomationError.message("This copy of Sarvkrit doesn't have that feature.")
        }
        let amount = milliliters ?? Double(feature.glassMilliliters)
        guard amount.isFinite, amount >= 1, amount <= Double(largestDrink) else {
            throw AutomationError.message("Enter an amount between 1 ml and 5 litres.")
        }
        feature.logDrink(milliliters: Int(amount.rounded()))
        return feature
    }

    static func checkMute(wanted: Bool, reading: MicrophoneMuter.Reading) throws {
        guard reading.hasDevice else {
            throw AutomationError.message("No microphone is connected.")
        }
        guard !reading.isUnsupported else {
            throw AutomationError.message("This microphone can't be muted by the Mac.")
        }
        guard reading.isMuted == wanted else {
            throw AutomationError.message(wanted
                ? "The microphone is still on. It didn't accept the mute."
                : "The microphone is still muted. Privacy Guard may be holding it.")
        }
    }
}

struct SetFeatureIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Sarvkrit Feature On or Off"
    static var description = IntentDescription(
        "Switches one of Sarvkrit's features, and gives back whether it is on.")
    static var openAppWhenRun = false

    @Parameter(title: "Feature")
    var feature: FeatureEntity

    @Parameter(title: "Operation", default: .toggle)
    var operation: SwitchOperation

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$operation) \(\.$feature)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: try Automation.set(operation, featureID: feature.id, in: .shared))
    }
}

struct GetFeatureStateIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Sarvkrit Feature"
    static var description = IntentDescription("Tells you whether one of Sarvkrit's features is on.")
    static var openAppWhenRun = false

    @Parameter(title: "Feature")
    var feature: FeatureEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Check whether \(\.$feature) is on")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard let found = AppState.shared.feature(withID: feature.id) else {
            throw AutomationError.message("This copy of Sarvkrit doesn't have that feature.")
        }
        return .result(value: AppState.shared.isEnabled(found))
    }
}

struct KeepMacAwakeIntent: AppIntent {
    static var title: LocalizedStringResource = "Keep Mac Awake"
    static var description = IntentDescription("""
        Turns Keep Awake on and starts the time again from now. Leave the duration empty to use \
        the one in Sarvkrit's settings. To stop, use Turn Sarvkrit Feature On or Off.
        """)
    static var openAppWhenRun = false

    @Parameter(title: "Duration")
    var duration: KeepAwakeDuration?

    static var parameterSummary: some ParameterSummary {
        Summary("Keep Mac awake for \(\.$duration)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try Automation.keepAwake(for: duration, in: .shared)
        return .result()
    }
}

struct LogWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Water"
    static var description = IntentDescription("""
        Adds a drink to today's count, and gives back today's total in millilitres. Leave the \
        amount empty to log one glass.
        """)
    static var openAppWhenRun = false

    @Parameter(title: "Amount", defaultUnit: .milliliters, supportsNegativeNumbers: false)
    var amount: Measurement<UnitVolume>?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) of water")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let water = try Automation.logWater(
            milliliters: amount?.converted(to: .milliliters).value, in: .shared)
        let total = water.unit.format(water.consumedToday)
        let goal = water.unit.format(water.goalMilliliters)
        return .result(value: water.consumedToday, dialog: "\(total) of \(goal) today.")
    }
}

struct MuteMicrophoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Mute Microphone"
    static var description = IntentDescription("""
        Mutes or unmutes the microphone, and gives back whether it is muted. Needs Mute Microphone \
        switched on in Sarvkrit.
        """)
    static var openAppWhenRun = false

    @Parameter(title: "Operation", default: .mute)
    var operation: MuteOperation

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$operation) the microphone")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let feature = try Automation.ready(MuteMicrophoneFeature.self, in: .shared)
        let (wanted, reading) = await feature.setMutedAndRead(operation.muted)
        try Automation.checkMute(wanted: wanted, reading: reading)
        return .result(value: reading.isMuted)
    }
}

struct SetAudioOutputIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Audio Output"
    static var description = IntentDescription("""
        Chooses where the Mac plays sound. Needs Audio Devices switched on in Sarvkrit.
        """)
    static var openAppWhenRun = false

    @Parameter(title: "Output")
    var output: AudioOutputEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Play sound through \(\.$output)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let feature = try Automation.ready(OutputSwitcherFeature.self, in: .shared)
        guard let device = await AudioOutputQuery.outputs().first(where: { $0.uid == output.id }) else {
            throw AutomationError.message("\(output.name) isn't connected.")
        }
        let switched = await Task.detached {
            AudioSystem.setDefaultDevice(device.id, kind: .output)
        }.value
        guard switched else {
            throw AutomationError.message("The Mac wouldn't switch to \(device.name).")
        }
        feature.refresh()
        return .result()
    }
}

struct TakeScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Take Screenshot"
    static var description = IntentDescription("""
        Starts one of Sarvkrit's captures, as its shortcut does. The shortcut carries on without \
        waiting for you to finish. Needs Screenshots switched on in Sarvkrit.
        """)
    static var openAppWhenRun = false

    @Parameter(title: "Capture", default: .area)
    var mode: ScreenshotMode

    static var parameterSummary: some ParameterSummary {
        Summary("Take a screenshot: \(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try Automation.ready(ScreenshotFeature.self, in: .shared).perform(mode.action)
        return .result()
    }
}
