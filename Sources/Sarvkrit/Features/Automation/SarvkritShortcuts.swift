import AppIntents

/// What Sarvkrit offers in Spotlight without any setting up.
///
/// **There can be only one of these in an app**, so every feature's entries live here. The actions
/// themselves are beside the features they drive, or in `SarvkritIntents.swift`; an action that
/// isn't listed here is still in the Shortcuts app.
struct SarvkritShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // One per link: "Open Linear", "Open GitHub".
        AppShortcut(
            intent: OpenQuickLinkIntent(),
            phrases: ["Open \(\.$link) in \(.applicationName)"],
            shortTitle: "Open Quick Link",
            systemImageName: "link")
        AppShortcut(
            intent: KeepMacAwakeIntent(),
            phrases: ["Keep my Mac awake with \(.applicationName)"],
            shortTitle: "Keep Mac Awake",
            systemImageName: "cup.and.saucer")
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: ["Log water in \(.applicationName)"],
            shortTitle: "Log Water",
            systemImageName: "drop")
        AppShortcut(
            intent: TakeScreenshotIntent(),
            phrases: ["Take a screenshot with \(.applicationName)"],
            shortTitle: "Take Screenshot",
            systemImageName: "camera.viewfinder")
        AppShortcut(
            intent: MuteMicrophoneIntent(),
            phrases: ["Mute my microphone with \(.applicationName)"],
            shortTitle: "Mute Microphone",
            systemImageName: "mic.slash")
    }

    /// Tells the system the list of links changed, so Spotlight shows the new names.
    static func refresh() {
        updateAppShortcutParameters()
    }
}
