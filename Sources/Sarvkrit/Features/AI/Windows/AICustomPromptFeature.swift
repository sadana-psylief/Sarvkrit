import AppKit
import SwiftUI

/// Select text, press ⌃⌥A, type what to do with it, see the answer, then Return to replace the
/// selection, ⌘C to copy, or Escape to leave everything as it was.
final class AICustomPromptFeature: Feature {
    static let featureID = "ai-custom-prompt"
    static let shortcut = AIShortcutSetting(
        key: "ai.customPrompt.shortcut",
        defaultShortcut: WindowShortcut(keyCode: 0, modifiers: [.maskControl, .maskAlternate]))   // A

    let id = featureID
    let category = FeatureCategory.ai
    let title = "Custom Prompt"
    let summary = "Tell the AI what to do with the selection"
    let details = """
        Select text anywhere and press the shortcut. Type what to do with it — "make it more \
        professional", "translate to Portuguese" — and press Return. Then Return replaces your \
        selection with the answer, ⌘C copies it, and Escape closes without changing anything.
        """
    let symbolName = "text.bubble"
    var shortcutHint: String? { Self.shortcut.current.displayString }
    let requirements: Set<Requirement> = []

    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.aiCustomPrompt)
    private var isActive = false
    private var panel: AIPanel?
    private var isOpening = false

    func activate() { isActive = true; applyHotkey() }
    func deactivate() { isActive = false; applyHotkey(); close() }

    func applyHotkey() {
        guard isActive else { return hotkey.unregister() }
        let shortcut = Self.shortcut.current
        let status = hotkey.register(keyCode: UInt32(shortcut.keyCode),
                        modifiers: CarbonModifiers.from(shortcut.flags)) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.open() } }
        }
        HotkeyClash.report(status, shortcut: shortcut.displayString, feature: title)
    }

    @MainActor
    private func open() {
        if panel != nil { return close() }   // pressing it again puts it away
        guard !isOpening else { return }     // still reading the selection from the first press
        guard AIFeature.isReady else {
            return ToastPresenter.shared.show(AIFeature.notReadyMessage, symbolName: "sparkles")
        }
        guard AXIsProcessTrusted() else {
            return ToastPresenter.shared.show("Allow Sarvkrit in Accessibility settings first",
                                              symbolName: "lock")
        }
        isOpening = true
        SelectionReader.readSelection { selection in
            MainActor.assumeIsolated {
                self.isOpening = false
                guard let selection,
                      !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return ToastPresenter.shared.show("Select some text first", symbolName: "text.cursor")
                }
                self.show(for: selection)
            }
        }
    }

    @MainActor
    private func show(for selection: Selection) {
        let model = AICustomPromptModel(selection: selection)
        let panel = AIPanel(size: NSSize(width: 560, height: 340))
        panel.onCancel = { [weak self] in self?.close() }
        model.onApply = { [weak self] text in
            self?.close()
            SelectionReader.replace(selection, with: text) { replaced in
                if !replaced {
                    ToastPresenter.shared.show("Could not replace the text", symbolName: "exclamationmark.triangle")
                }
            }
        }
        self.panel = panel
        panel.present(AICustomPromptView(model: model))
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        panel.onCancel = nil
        panel.orderOut(nil)
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(AIWindowDetailView(feature: self, owner: .customPrompt, setting: Self.shortcut,
                                   onShortcutChange: { [weak self] in self?.applyHotkey() }))
    }
}

@MainActor
final class AICustomPromptModel: ObservableObject {
    let selection: Selection
    @Published var instruction = "" { didSet { if instruction != ranWith { result = nil } } }
    @Published var result: String?
    @Published var error: String?
    @Published var isWorking = false
    private var ranWith: String?
    var onApply: ((String) -> Void)?

    init(selection: Selection) { self.selection = selection }

    /// Return: ask when there is no answer for this instruction yet, apply when there is.
    func submit() {
        if let result, instruction == ranWith { return apply(result) }
        run()
    }

    private func run() {
        let instruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty, !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            let answer = await AIClient.complete(system: AIPromptText.systemPrompt(for: instruction),
                                                 user: selection.text)
            isWorking = false
            switch answer {
            case .success(let text):
                // Changed while waiting: this answer is for the old words, so drop it.
                guard self.instruction.trimmingCharacters(in: .whitespacesAndNewlines) == instruction
                else { return }
                ranWith = self.instruction
                result = AIPromptText.keepingEdges(
                    of: selection.text, around: AIPromptText.unwrap(text, original: selection.text))
            case .failure(let failure):
                error = failure.message
            }
        }
    }

    private func apply(_ text: String) { onApply?(text) }

    func copy() {
        guard let result else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.trimmingCharacters(in: .whitespacesAndNewlines),
                                       forType: .string)
        ToastPresenter.shared.show("Copied", symbolName: "doc.on.doc")
    }
}

struct AICustomPromptView: View {
    @ObservedObject var model: AICustomPromptModel
    @FocusState private var focused: Bool

    var body: some View {
        AIPanelCard {
            Text(model.selection.text.trimmingCharacters(in: .whitespacesAndNewlines))
                .lineLimit(2)
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                Image(systemName: "sparkles").foregroundStyle(.secondary)
                TextField("What should I do with this text?", text: $model.instruction)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { model.submit() }
                if model.isWorking { ProgressView().controlSize(.small) }
            }

            Divider()

            if let error = model.error {
                Text(error).foregroundStyle(Theme.Palette.alert)
            } else if let result = model.result {
                AIAnswerView(text: result)
            } else {
                Text(model.isWorking ? "Working…" : "Press Return to ask.")
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Text(model.result == nil ? "⎋ close" : "↩ replace selection   ⌘C copy   ⎋ close")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Copy") { model.copy() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(model.result == nil)
                    .opacity(0)   // only here for ⌘C
                    .frame(width: 0)
            }
        }
        .onAppear { focused = true }
    }
}
