import SwiftUI

/// The first page: what is happening, the readings, a row for everything that is on, and the tools.
struct MenuHome: View {
    let sources: MenuBarSources
    let actions: MenuBarView.Actions
    let panels: [TrayPanel]
    let open: (String) -> Void

    @EnvironmentObject private var app: AppState
    @ObservedObject private var usage = UsageCount.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.lg) {
            MenuHeadlineView(sources: sources)
            notices
            // The gauges say what the System row would, so they stand in for it.
            if panels.contains(where: { $0.id == SystemMonitorFeature.systemPanelID }) {
                MenuGauges(monitor: sources.monitor) { open(SystemMonitorFeature.systemPanelID) }
            }
            rows
            if !actions.available.isEmpty { tools }
            footer
        }
    }

    @ViewBuilder
    private var notices: some View {
        let missing = app.unmetRequirementsInOrder
        if !missing.isEmpty || isUpdateAvailable || usage.needsNotice {
            VStack(spacing: Theme.Space.sm) {
                // One each: two features can be waiting for two different permissions.
                ForEach(missing, id: \.self) { requirement in
                    PermissionBanner(requirement: requirement) { app.permissions.request(requirement) }
                }
                if case .available(let release) = app.updates.state {
                    UpdateBanner(version: release.version?.description ?? release.tagName) {
                        MainWindowController.shared.show(selecting: SidebarItem.generalID)
                    }
                }
                if usage.needsNotice { UsageCountNotice(usage: usage) }
            }
            .padding(.horizontal, Theme.Metrics.rowInset)
        }
    }

    private var isUpdateAvailable: Bool {
        if case .available = app.updates.state { return true }
        return false
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(panels.filter { $0.id != SystemMonitorFeature.systemPanelID }) { panel in
                MenuRow(symbolName: panel.symbolName, title: panel.title, accessory: panel.accessory) {
                    open(panel.id)
                }
            }
            MenuRow(symbolName: "switch.2", title: "Features", accessory: AnyView(featureCount)) {
                open(MenuBarView.featuresID)
            }
        }
    }

    private var featureCount: some View {
        Text("\(app.features.filter { app.isEnabled($0) && !app.isBlocked($0) }.count) on")
            .monospacedDigit()
            .foregroundStyle(Theme.Palette.inkQuiet)
            .allowsHitTesting(false)
    }

    private var tools: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(actions.available) { action in
                MenuTool(action: action, recording: sources.recording) { actions.perform(action) }
            }
        }
    }

    private var footer: some View {
        HStack {
            MenuFootButton(title: "Settings…", action: actions.openWindow).keyboardShortcut(",")
            Spacer()
            MenuFootButton(title: "Quit Sarvkrit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

private struct MenuHeadlineView: View {
    let sources: MenuBarSources
    @ObservedObject private var keepAwake: KeepAwakeFeature
    @ObservedObject private var micMute: MuteMicrophoneFeature
    @ObservedObject private var privacy: PrivacyGuardFeature
    @ObservedObject private var water: WaterReminderFeature
    @ObservedObject private var recording: ScreenRecordingFeature

    init(sources: MenuBarSources) {
        self.sources = sources
        keepAwake = sources.keepAwake
        micMute = sources.micMute
        privacy = sources.privacy
        water = sources.water
        recording = sources.recording
    }

    var body: some View {
        // The time left is in minutes, and nothing publishes as it passes.
        TimelineView(.periodic(from: .now, by: 10)) { _ in
            let headline = MenuHeadline.make(
                icon: sources.iconState, isRecording: recording.isRecording, isKeptAwake: keepAwake.isRunning,
                sleepDisabled: keepAwake.systemSleepDisabled, remaining: keepAwake.remainingTime)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline.title).font(.system(size: Theme.Typography.stat, weight: .semibold))
                Text(headline.detail)
                    .font(.system(size: Theme.Typography.title))
                    .foregroundStyle(Theme.Palette.inkQuiet)
            }
        }
        .padding(.horizontal, Theme.Metrics.rowInset)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct MenuGauges: View {
    @ObservedObject var monitor: SystemMonitorFeature
    let open: () -> Void

    var body: some View {
        let snapshot = monitor.reading.snapshot
        let memory = snapshot.memory
        Button(action: open) {
            HStack(spacing: Theme.Space.sm) {
                RimGauge(fraction: snapshot.cpu?.usage.map { $0 / 100 },
                         value: snapshot.cpu?.usage.map { "\(Int(min(100, $0).rounded()))" }, label: "CPU %")
                RimGauge(fraction: memory?.usagePercent.map { $0 / 100 },
                         value: memory.map { String(format: "%.0f", Double($0.used) / 1_073_741_824) },
                         label: "Memory GB")
                RimGauge(fraction: snapshot.cpu?.celsius.map { $0 / 100 },
                         value: snapshot.cpu?.celsius.map { "\(Int($0.rounded()))°" }, label: "Heat")
            }
            .padding(.horizontal, Theme.Metrics.rowInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickableCursor()
        .accessibilityHint("Opens System")
    }
}

/// A named row with its reading, which opens a page. The accessory may be a switch, so it sits on top
/// of the button rather than inside it.
private struct MenuRow: View {
    let symbolName: String
    let title: String
    let accessory: AnyView?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.md) {
                RowIcon(symbolName: symbolName)
                Text(title).font(.system(size: Theme.Typography.title))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Metrics.rowInset)
            .frame(height: Theme.Metrics.panelRowHeight)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(isHovering ? Theme.Palette.hairline : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            accessory
                .font(.system(size: Theme.Typography.title))
                .lineLimit(1)
                .padding(.trailing, Theme.Metrics.rowInset)
        }
        .onHover { isHovering = $0 }
        .standardMotion(value: isHovering)
        .clickableCursor()
    }
}

private struct MenuTool: View {
    let action: QuickAction
    @ObservedObject var recording: ScreenRecordingFeature
    let perform: () -> Void

    @State private var isHovering = false

    var body: some View {
        let isStop = action == .record && recording.isRecording
        Button(action: perform) {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: isStop ? "stop.circle.fill" : action.symbolName)
                    .font(.system(size: Theme.Typography.metric))
                    .foregroundStyle(isStop ? Theme.Palette.alert : Theme.Palette.ink)
                    .frame(height: Theme.Space.lg)
                Text(isStop ? "Stop" : action.title).font(.system(size: Theme.Typography.caption))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.sm)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(isHovering ? Theme.Palette.hairline : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .standardMotion(value: isHovering)
        .clickableCursor()
    }
}

private struct MenuFootButton: View {
    let title: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: Theme.Typography.body))
                .foregroundStyle(isHovering ? Theme.Palette.ink : Theme.Palette.inkQuiet)
                .padding(.horizontal, Theme.Metrics.rowInset)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .clickableCursor()
    }
}
