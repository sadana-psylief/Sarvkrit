import SwiftUI

/// What the menu panel is drawn from. Each feature is handed in directly, because SwiftUI doesn't see
/// a change inside one that is only reached through `AppState`.
struct MenuBarSources {
    let keepAwake: KeepAwakeFeature
    let micMute: MuteMicrophoneFeature
    let privacy: PrivacyGuardFeature
    let monitor: SystemMonitorFeature
    let water: WaterReminderFeature
    let recording: ScreenRecordingFeature

    /// Nil when one of them is missing, which only a registry that lost a feature can cause.
    init?(_ features: [Feature]) {
        func find<F>(_: F.Type) -> F? { features.lazy.compactMap { $0 as? F }.first }
        guard let keepAwake = find(KeepAwakeFeature.self), let micMute = find(MuteMicrophoneFeature.self),
              let privacy = find(PrivacyGuardFeature.self), let monitor = find(SystemMonitorFeature.self),
              let water = find(WaterReminderFeature.self), let recording = find(ScreenRecordingFeature.self)
        else { return nil }
        self.keepAwake = keepAwake
        self.micMute = micMute
        self.privacy = privacy
        self.monitor = monitor
        self.water = water
        self.recording = recording
    }

    var iconState: MenuBarIconState {
        .current(keepAwakeRunning: keepAwake.isRunning, systemSleepDisabled: keepAwake.systemSleepDisabled,
                 microphoneMuted: micMute.isMuted || privacy.isMicrophoneMuted,
                 cameraOn: privacy.isCameraOn, thirst: water.thirst)
    }
}

/// The menu panel. It opens on what is happening now, and each row leads to a page of its own.
///
/// There used to be a strip of nine unlabelled tabs, and it opened on whichever was used last. A row
/// has room for its name and its reading, so most visits end without a second click.
struct MenuBarView: View {
    struct Actions {
        var available: [QuickAction] = []
        var perform: (QuickAction) -> Void = { _ in }
        var openWindow: () -> Void = {}
    }

    @EnvironmentObject private var app: AppState
    let sources: MenuBarSources
    let actions: Actions
    /// The page showing, or nil for the first one. Not remembered: the panel is for a look at now.
    @State var page: String?

    var body: some View {
        Group {
            // Looked up each time, so a page whose feature is switched off elsewhere falls back here.
            if let panel = panels.first(where: { $0.id == page }) {
                MenuPage(title: panel.title, back: { page = nil }) { panel.content() }
            } else if page == Self.featuresID {
                MenuPage(title: "Features", back: { page = nil }) { FeaturesPanelView() }
            } else {
                MenuHome(sources: sources, actions: actions, panels: panels) { page = $0 }
            }
        }
        // The page changes at once and the panel moves to fit it. A fade here showed both pages on top of
        // each other: the old one stays, at full strength, until the new one has finished arriving.
        .padding(.horizontal, Theme.Space.sm)
        .padding(.vertical, Theme.Space.lg)
        .frame(width: Theme.Size.dropdownWidth)
        .foregroundStyle(Theme.Palette.ink)
        .tint(Theme.Palette.live)
        // Opening this doesn't make the app active, so nothing else would look for an update for
        // somebody who never opens the window. It reads a file and publishes only a changed answer.
        .onAppear { app.updates.refresh() }
    }

    static let featuresID = "features"

    private var panels: [TrayPanel] { TrayPanel.merged(app.contributedTrayPanels) }
}

private struct MenuPage<Content: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            Button(action: back) {
                HStack(spacing: Theme.Space.sm) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: Theme.Typography.body, weight: .semibold))
                        .foregroundStyle(Theme.Palette.inkQuiet)
                    Text(title).font(.system(size: Theme.Typography.metric, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Metrics.rowInset)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[")
            .clickableCursor()
            .accessibilityLabel("Back")
            .accessibilityHint("Leaves \(title)")

            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: Theme.Size.panelMaxContentHeight)
        }
    }
}
