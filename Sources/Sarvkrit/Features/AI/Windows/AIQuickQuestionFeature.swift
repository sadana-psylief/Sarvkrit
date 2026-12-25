import AppKit
import SwiftUI

/// Press ⌃⌥Q, type one question, read one answer. No history: a new question replaces the
/// answer, and Escape closes it.
final class AIQuickQuestionFeature: Feature {
    static let featureID = "ai-quick-question"
    static let shortcut = AIShortcutSetting(
        key: "ai.quickQuestion.shortcut",
        defaultShortcut: WindowShortcut(keyCode: 12, modifiers: [.maskControl, .maskAlternate]))   // Q

    /// Short and direct: these are "where is X in macOS settings?" questions.
    static let systemPrompt = """
        Answer the question briefly and directly. Give the answer first, in a few sentences or \
        short steps, with no introduction and no closing remarks. Use simple Markdown only when \
        it helps (bold, short lists, `code`). If you are not sure, say so in one line.
        """

    let id = featureID
    let category = FeatureCategory.ai
    let title = "Quick Question"
    let summary = "Ask one question, get one answer"
    let details = """
        Press the shortcut, type a question — "where is Night Shift in macOS settings?" — and \
        press Return. The answer appears in the same small window. ⌘C copies it, and Escape \
        closes it. Nothing is kept: each question starts fresh.
        """
    let symbolName = "questionmark.bubble"
    var shortcutHint: String? { Self.shortcut.current.displayString }
    let requirements: Set<Requirement> = []

    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.aiQuickQuestion)
    private var isActive = false
    private var panel: AIPanel?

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
        guard AIFeature.isReady else {
            return ToastPresenter.shared.show(AIFeature.notReadyMessage, symbolName: "sparkles")
        }
        let panel = AIPanel(size: NSSize(width: 600, height: 380))
        panel.onCancel = { [weak self] in self?.close() }
        self.panel = panel
        panel.present(AIQuickQuestionView(model: AIQuickQuestionModel()))
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        panel.onCancel = nil
        panel.orderOut(nil)
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(AIWindowDetailView(feature: self, owner: .quickQuestion, setting: Self.shortcut,
                                   onShortcutChange: { [weak self] in self?.applyHotkey() }))
    }
}

@MainActor
final class AIQuickQuestionModel: ObservableObject {
    @Published var question = ""
    @Published var answer: String?
    @Published var error: String?
    @Published var isWorking = false

    func ask() {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isWorking else { return }
        isWorking = true
        error = nil
        answer = nil
        Task {
            let result = await AIClient.complete(system: AIQuickQuestionFeature.systemPrompt,
                                                 user: question)
            isWorking = false
            switch result {
            case .success(let text): answer = text
            case .failure(let failure): error = failure.message
            }
        }
    }

    func copy() {
        guard let answer else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer, forType: .string)
        ToastPresenter.shared.show("Copied", symbolName: "doc.on.doc")
    }
}

struct AIQuickQuestionView: View {
    @ObservedObject var model: AIQuickQuestionModel
    @FocusState private var focused: Bool

    var body: some View {
        AIPanelCard {
            HStack {
                Image(systemName: "questionmark.bubble").foregroundStyle(.secondary)
                TextField("Ask a question", text: $model.question)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { model.ask() }
                if model.isWorking { ProgressView().controlSize(.small) }
            }

            Divider()

            if let error = model.error {
                Text(error).foregroundStyle(Theme.Palette.alert)
            } else if let answer = model.answer {
                AIAnswerView(text: answer)
            } else {
                Text(model.isWorking ? "Thinking…" : "Press Return to ask.")
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Text(model.answer == nil ? "⎋ close" : "⌘C copy   ⎋ close")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Copy") { model.copy() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(model.answer == nil)
                    .opacity(0)   // only here for ⌘C
                    .frame(width: 0)
            }
        }
        .onAppear { focused = true }
    }
}
