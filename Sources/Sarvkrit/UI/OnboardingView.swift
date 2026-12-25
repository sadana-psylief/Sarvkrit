import SwiftUI

/// What Sarvkrit looks like at work, and only then what it needs.
///
/// The first thing here can be tried without giving the app any access. The permission poll flips its
/// row by itself, so there is nothing to come back and confirm.
struct OnboardingView: View {
    @EnvironmentObject private var app: AppState
    var onFinish: () -> Void

    var body: some View {
        Form {
            if let notch = app.features.compactMap({ $0 as? NotchFeature }).first,
               let keepAwake = app.features.compactMap({ $0 as? KeepAwakeFeature }).first {
                // In the form, so it scrolls with it. Above it, the text would set how small the window
                // can be, and that came to 1,820 points.
                Section {
                    NotchTrial(notch: notch, keepAwake: keepAwake)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            access
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.Palette.paper)
        .navigationTitle("Set Up Sarvkrit")
    }

    private var access: some View {
        Section {
            LabeledContent("Accessibility access") {
                Label(app.permissions.isTrusted ? "Granted" : "Not granted yet",
                      systemImage: app.permissions.isTrusted ? "checkmark" : "circle.dashed")
                    .foregroundStyle(Theme.Palette.inkQuiet)
            }
            HStack(spacing: Theme.Space.md) {
                if app.permissions.isTrusted {
                    Button("Continue") {
                        app.hasCompletedOnboarding = true
                        onFinish()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Allow Access…") { app.permissions.requestAccess() }
                        .keyboardShortcut(.defaultAction)
                    // macOS only shows its own prompt once per install, so the direct link is the
                    // reliable path on every run after the first.
                    Button("Open System Settings") { app.permissions.openSystemSettings() }
                    Spacer(minLength: 0)
                    // Not finished, so this page stays in the sidebar.
                    Button("Not Now", action: onFinish).buttonStyle(.link)
                }
            }
        } header: {
            Text("For keys, clicks and windows")
        } footer: {
            // The update check is on by default and macOS announces it as a background item on the next
            // launch, so it is said here first.
            Text("""
                Some features need Accessibility access. With it, Sarvkrit watches only for the keys and \
                clicks you switch on. It doesn't record what you type, and none of it leaves your Mac.

                Separately, Sarvkrit asks sarvkrit.com once a day whether there's a newer version. That \
                runs as a background item you can switch off in Settings. It can also count this Mac \
                anonymously, and the menu tells you before it does.
                """)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The notch with a real Keep Awake countdown.
///
/// Not the volume, which would need the access this page has not asked for yet.
struct NotchTrial: View {
    @ObservedObject var notch: NotchFeature
    @ObservedObject var keepAwake: KeepAwakeFeature
    @EnvironmentObject private var app: AppState

    /// What to put back.
    @State private var before: (notch: Bool, duration: KeepAwakeDuration)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            KeepAwakePreview(feature: keepAwake)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Welcome to Sarvkrit")
                    .font(.system(size: Theme.Typography.stat, weight: .semibold))
                    .foregroundStyle(Theme.Palette.ink)
                Text("""
                    When Sarvkrit is busy, a thin line shows it at the top of your screen. It drains as \
                    time runs out. Point at it for more.
                    """)
                    .foregroundStyle(Theme.Palette.inkQuiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if before != nil, keepAwake.isRunning {
                HStack {
                    Text("Your Mac will stay awake for 30 minutes. Look at the top of your screen.")
                        .foregroundStyle(Theme.Palette.ink)
                    Spacer(minLength: Theme.Space.md)
                    Button("Turn It Off", action: stop)
                }
            } else if !keepAwake.isRunning, !keepAwake.lidClosed {
                // With the lid setting on, starting would ask for a password.
                Button("Try It: Keep My Mac Awake for 30 Minutes", action: start)
            }
        }
    }

    private func start() { before = Self.start(notch, keepAwake, in: app) }

    private func stop() {
        if let before { Self.stop(notch, keepAwake, in: app, putBack: before) }
        before = nil
    }

    static func start(_ notch: NotchFeature, _ keepAwake: KeepAwakeFeature,
                      in app: AppState) -> (notch: Bool, duration: KeepAwakeDuration) {
        let before = (app.isEnabled(notch), keepAwake.duration)
        app.setEnabled(notch, true)
        keepAwake.duration = .thirtyMinutes
        // Off first: a countdown that ran out leaves the switch on with nothing behind it.
        app.setEnabled(keepAwake, false)
        app.setEnabled(keepAwake, true)
        return before
    }

    static func stop(_ notch: NotchFeature, _ keepAwake: KeepAwakeFeature, in app: AppState,
                     putBack before: (notch: Bool, duration: KeepAwakeDuration)) {
        app.setEnabled(keepAwake, false)
        keepAwake.duration = before.duration
        app.setEnabled(notch, before.notch)
    }
}
