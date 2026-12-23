import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Export and import, in the General pane.
@MainActor
struct SettingsBackupSection: View {
    @EnvironmentObject private var app: AppState
    /// Read and waiting for a yes.
    @State private var pending: SettingsBackup?
    @State private var problem: Problem?

    private struct Problem {
        let title: String
        let message: String
        /// Set when an import stopped part way: the app's stores no longer match the disk.
        var needsRelaunch = false
    }

    var body: some View {
        Section {
            LabeledContent("Settings Backup") {
                HStack(spacing: Theme.Space.sm) {
                    Button("Export…") { export() }
                    Button("Import…") { chooseFile() }
                }
            }
            .confirmationDialog("Replace your settings?",
                                isPresented: Binding(get: { pending != nil },
                                                     set: { if !$0 { pending = nil } }),
                                presenting: pending) { backup in
                Button("Replace and Restart", role: .destructive) { restore(backup) }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text(consequences(of: backup))
            }
            .alert(problem?.title ?? "",
                   isPresented: Binding(get: { problem != nil },
                                        set: { if !$0 { problem = nil } }),
                   presenting: problem) { problem in
                Button("OK") {
                    if problem.needsRelaunch { ScreenRecordingRelaunch.relaunch() }
                }
            } message: { problem in
                Text(problem.message)
            }
        } footer: {
            Text("Saves your switches, shortcuts, options, file rules, snippets, saved prompts, quick links and background presets in one file. It isn't encrypted, so anything typed into a snippet, rule, prompt or link can be read from it. Clipboard history, the Shelf, captures and recordings are not included, and neither are your AI keys or the web address of an Other AI service. Fan speed and Keep Awake with the lid closed ask for your password, so set those again by hand.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Export

    private func export() {
        let panel = NSSavePanel()
        let date = Date().formatted(
            Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        panel.nameFieldStringValue = "Sarvkrit Settings \(date).\(SettingsBackup.fileExtension)"
        panel.allowedContentTypes = [Self.contentType]
        panel.message = "The file holds your snippets, file rules and folder locations, unencrypted."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let backup = try SettingsBackup.capture(from: .live,
                                                    launchAtLogin: app.launchAtLogin,
                                                    appVersion: AboutView.version)
            try SettingsBackup.writePrivately(backup.encoded(), to: url)
            ToastPresenter.shared.show("Settings exported", symbolName: "square.and.arrow.up")
        } catch {
            problem = Problem(title: "Couldn't export your settings",
                              message: error.localizedDescription)
        }
    }

    // MARK: - Import

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [Self.contentType]
        panel.message = "Choose a Sarvkrit settings backup."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            pending = try SettingsBackup.decode(Data(contentsOf: url))
        } catch {
            problem = Problem(title: "Couldn't import that file",
                              message: error.localizedDescription)
        }
    }

    /// Says what will start happening, because a backup can switch on things that move and delete
    /// files — and the file may not be one the user made.
    private func consequences(of backup: SettingsBackup) -> String {
        let enabled = app.features.filter { backup.enabledFeatureIDs.contains($0.id) }
        var lines = [
            "Saved \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)). Only import a file you made or trust.",
            enabled.isEmpty
                ? "It switches every feature off."
                : "Features it has on: \(enabled.map(\.title).joined(separator: ", ")).",
        ]
        if backup.switchedOnRuleCount > 0 {
            lines.append("File rules switched on: \(backup.switchedOnRuleCount). They can move or trash files.")
        }
        if enabled.contains(where: { $0 is TrashCleanupFeature }) {
            lines.append("Trash Cleanup permanently deletes old items from the Trash.")
        }
        lines.append("Your current settings are saved first. Close any open editor, because Sarvkrit restarts.")
        return lines.joined(separator: "\n\n")
    }

    private func restore(_ backup: SettingsBackup) {
        let recording = app.features.compactMap { $0 as? ScreenRecordingFeature }.first
        if ExportQueue.shared.isBusy || recording?.recorder.isRecording == true
            || recording?.recorder.isStarting == true {
            problem = Problem(title: "Not while Sarvkrit is busy",
                              message: "Finish the recording or export, then import again.")
            return
        }

        do {
            try backup.restore(into: .live,
                               currentLaunchAtLogin: app.launchAtLogin,
                               appVersion: AboutView.version)
            app.launchAtLogin = backup.launchAtLogin
            ScreenRecordingRelaunch.relaunch()
        } catch {
            var failed = Problem(title: "Couldn't import your settings",
                                 message: error.localizedDescription)
            if let failure = error as? SettingsBackup.Failure, case .interrupted = failure {
                failed.needsRelaunch = true
            }
            problem = failed
        }
    }

    private static let contentType =
        UTType(filenameExtension: SettingsBackup.fileExtension) ?? .propertyList
}
