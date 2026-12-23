import AppKit
import SwiftUI

/// Select text, press a prompt's shortcut, and the AI's version replaces it.
///
/// Proofread (⌃⌥P) ships in the list; you add your own. If anything fails, the selection is
/// left exactly as it was.
final class AIPromptsFeature: Feature {
    static let featureID = "ai-prompts"

    let id = featureID
    let category = FeatureCategory.ai
    let title = "Saved Prompts"
    let summary = "Rewrite the selection with a shortcut"
    let details = """
        Select text anywhere and press a prompt's shortcut — ⌃⌥P to proofread. The text is sent \
        to your AI service and the answer replaces your selection. If something goes wrong, \
        your text is not changed.
        """
    let symbolName = "text.badge.checkmark"
    var shortcutHint: String? { AIPromptStore.shared.prompts.first?.shortcut?.displayString }
    let requirements: Set<Requirement> = []

    private var hotkeys: [GlobalHotkey] = []
    private var isActive = false
    private var isRunning = false

    init() {
        AIPromptStore.shared.onChange = { [weak self] in self?.applyHotkeys() }
    }

    func activate() {
        isActive = true
        applyHotkeys()
    }

    func deactivate() {
        isActive = false
        applyHotkeys()
    }

    /// One Carbon hot key per prompt that has a shortcut.
    func applyHotkeys() {
        hotkeys.forEach { $0.unregister() }
        hotkeys = []
        guard isActive else { return }
        for (index, prompt) in AIPromptStore.shared.prompts.enumerated() {
            guard let shortcut = prompt.shortcut else { continue }
            let hotkey = GlobalHotkey(id: GlobalHotkey.ID.aiPromptsBase + UInt32(index))
            let promptID = prompt.id
            let status = hotkey.register(
                keyCode: UInt32(shortcut.keyCode),
                // Carbon masks, not CGEventFlags — see `CarbonModifiers`.
                modifiers: CarbonModifiers.from(shortcut.flags)
            ) { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.run(promptID) } }
            }
            HotkeyClash.report(status, shortcut: shortcut.displayString, feature: title)
            hotkeys.append(hotkey)
        }
    }

    @MainActor
    private func run(_ promptID: UUID) {
        guard !isRunning else { return }   // one at a time: two would paste over each other
        guard let prompt = AIPromptStore.shared.prompts.first(where: { $0.id == promptID }) else { return }
        guard AIFeature.isReady else {
            return ToastPresenter.shared.show(AIFeature.notReadyMessage, symbolName: "sparkles")
        }
        guard AXIsProcessTrusted() else {
            return ToastPresenter.shared.show("Allow Sarvkrit in Accessibility settings first",
                                              symbolName: "lock")
        }
        isRunning = true
        SelectionReader.readSelection { selection in
            MainActor.assumeIsolated {
                guard let selection, !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.isRunning = false
                    return ToastPresenter.shared.show("Select some text first", symbolName: "text.cursor")
                }
                ToastPresenter.shared.show("\(prompt.name.isEmpty ? "Working" : prompt.name)…",
                                           symbolName: "sparkles")
                Task { @MainActor in
                    let result = await AIClient.complete(
                        system: AIPromptText.systemPrompt(for: prompt.instruction),
                        user: selection.text)
                    switch result {
                    case .success(let answer):
                        let text = AIPromptText.keepingEdges(
                            of: selection.text,
                            around: AIPromptText.unwrap(answer, original: selection.text))
                        SelectionReader.replace(selection, with: text) { replaced in
                            self.isRunning = false
                            if !replaced {
                                ToastPresenter.shared.show("Could not replace the text", symbolName: "exclamationmark.triangle")
                            }
                        }
                    case .failure(let error):
                        self.isRunning = false
                        ToastPresenter.shared.show(error.message, symbolName: "exclamationmark.triangle")
                    }
                }
            }
        }
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(AIPromptsDetailView(feature: self, store: .shared))
    }
}

struct AIPromptsDetailView: View {
    let feature: AIPromptsFeature
    @ObservedObject var store: AIPromptStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section {
                Toggle("Enable Saved Prompts", isOn: app.binding(for: feature))
            } footer: {
                Text(feature.details).font(.caption).foregroundStyle(.secondary)
            }

            ForEach($store.prompts) { $prompt in
                Section {
                    TextField("Name", text: $prompt.name)
                    LabeledContent("Shortcut") {
                        ShortcutRecorderView(
                            action: AIPromptShortcut(promptID: prompt.id, name: prompt.name),
                            current: prompt.shortcut,
                            existing: otherShortcuts,
                            onRecord: { shortcut in record(shortcut, for: prompt.id) },
                            onRecordingChanged: { _ in })
                    }
                    TextField("What to do with the selected text", text: $prompt.instruction,
                              axis: .vertical)
                        .lineLimit(2...6)
                    Button("Remove Prompt", role: .destructive) {
                        store.prompts.removeAll { $0.id == prompt.id }
                    }
                }
            }

            Section {
                HStack {
                    Button("Add Prompt") {
                        store.prompts.append(AIPrompt(name: "", instruction: "", shortcut: nil))
                    }
                    Menu("Add Ready-made Prompt") {
                        ForEach(AIPrompt.readyMade) { example in
                            Button(example.name) { store.prompts.append(example.copyToAdd()) }
                        }
                    }
                    .fixedSize()
                }
            } footer: {
                Text("Click a shortcut to change it; Delete clears it. Every prompt can be edited.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Saved Prompts")
    }

    private var otherShortcuts: [AIPromptShortcut: WindowShortcut] {
        var result: [AIPromptShortcut: WindowShortcut] = [:]
        for prompt in store.prompts {
            if let shortcut = prompt.shortcut {
                result[AIPromptShortcut(promptID: prompt.id, name: prompt.name)] = shortcut
            }
        }
        return result
    }

    /// A combination already used by another prompt moves to this one, as elsewhere in the app.
    private func record(_ shortcut: WindowShortcut?, for id: UUID) {
        var prompts = store.prompts
        if let shortcut {
            for index in prompts.indices where prompts[index].shortcut == shortcut && prompts[index].id != id {
                prompts[index].shortcut = nil
            }
        }
        if let index = prompts.firstIndex(where: { $0.id == id }) { prompts[index].shortcut = shortcut }
        store.prompts = prompts
    }
}
