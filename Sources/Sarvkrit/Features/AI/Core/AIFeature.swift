import AppKit
import SwiftUI

/// Which AI service, your key for it, and the model — the part every AI action shares.
///
/// Turns itself on when a key is saved: with your own key there is nothing to opt into twice.
/// Everything that sends text to an AI service lives under `Features/AI/` and nothing outside
/// it depends on this, so the AI part can be lifted out on its own.
final class AIFeature: Feature {
    static let featureID = "ai"

    let id = featureID
    let category = FeatureCategory.ai
    let title = "AI"
    let summary = "Your AI service, key and model"
    let details = """
        The AI actions send the text you select, or the question you type, to the AI service you \
        choose — OpenRouter, Anthropic, OpenAI, Google Gemini, or any OpenAI-compatible service \
        such as Groq or a model on your own Mac — using your own API key, and show or paste back \
        the answer. Nothing is sent until you use one. Keys are kept in your Mac's Keychain.
        """
    let symbolName = "sparkles"
    let requirements: Set<Requirement> = []

    /// Whether AI actions may run: switched on, and the chosen service set up.
    @MainActor
    static var isReady: Bool {
        guard let feature = AppState.shared.feature(withID: featureID) else { return false }
        return AppState.shared.isEnabled(feature) && AISettings.isConfigured(AISettings.provider)
    }

    /// Why AI actions can't run yet, in words that say what to do.
    @MainActor
    static var notReadyMessage: String {
        if let feature = AppState.shared.feature(withID: featureID), !AppState.shared.isEnabled(feature) {
            return "Turn on AI in Sarvkrit's AI settings."
        }
        let provider = AISettings.provider
        if provider.needsKey, !AIKeychain.hasKey(for: provider) { return AIError.noKey.message }
        if AISettings.endpoint(for: provider) == nil { return AIError.noAddress.message }
        return AIError.noModel.message
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(AIDetailView(feature: self))
    }
}

/// What leaves the Mac and who gets it, said beside the switch. The README's Privacy section says
/// the same at more length: change both when `AIRequests.request` changes.
enum AIPrivacyNote {
    static func text(for provider: AIProvider, address: String) -> String {
        let service = provider == .custom
            ? AIRequests.chatEndpoint(from: address)?.host ?? "the service you enter below"
            : provider.title
        let key = provider.needsKey ? "your key" : "your key (if you added one)"
        var note = """
            AI is your choice, with your own key or your own model. Nothing is sent to an AI service \
            until you use an AI action or check your setup here.

            An action sends the text you selected or the question you typed, the instruction, the \
            model name and \(key) straight to \(service). The request also carries what macOS adds \
            to web requests, such as the app's version and your language. Sarvkrit's makers get none \
            of it.
            """
        if provider == .openRouter {
            note += " OpenRouter passes your text on to a company that runs the model."
        }
        return note
    }
}

struct AIDetailView: View {
    let feature: AIFeature
    @EnvironmentObject private var app: AppState

    @State private var provider = AISettings.provider
    @State private var newKey = ""
    @State private var hasKey = AIKeychain.hasKey(for: AISettings.provider)
    @State private var model = AISettings.model(for: AISettings.provider)
    @State private var address = AISettings.customAddress
    @State private var checkResult: String?
    @State private var isChecking = false

    var body: some View {
        Form {
            Section {
                Toggle("Enable AI", isOn: app.binding(for: feature))
            } footer: {
                Text(AIPrivacyNote.text(for: provider, address: address))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Service", selection: $provider) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: provider) { _, value in
                    AISettings.provider = value
                    hasKey = AIKeychain.hasKey(for: value)
                    model = AISettings.model(for: value)
                    newKey = ""
                    checkResult = nil
                }
            } header: {
                Text("AI service")
            }

            if provider == .custom {
                Section {
                    TextField("https://api.groq.com/openai/v1", text: $address)
                        .labelsHidden()
                        .onChange(of: address) { _, value in AISettings.customAddress = value }
                        .onSubmit(turnOnIfReady)
                    if !address.isEmpty, AIRequests.chatEndpoint(from: address) == nil {
                        Text("This address can't be used. Use https, or http only for this Mac.")
                            .font(.caption).foregroundStyle(Theme.Palette.alert)
                    }
                } header: {
                    Text("Web address")
                } footer: {
                    Text("Examples: https://api.groq.com/openai/v1, https://api.mistral.ai/v1, https://api.deepseek.com, or localhost:11434/v1 for Ollama.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                if hasKey {
                    LabeledContent("API key", value: "Saved in Keychain")
                    HStack {
                        Button("Check Key", action: check).disabled(isChecking)
                        Button("Remove Key", role: .destructive) {
                            AIKeychain.delete(for: provider)
                            hasKey = false
                            checkResult = nil
                        }
                    }
                } else {
                    SecureField(provider.keyPlaceholder, text: $newKey)
                    HStack {
                        Button("Save Key", action: save)
                            .disabled(newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if !provider.needsKey {
                            Button("Check", action: check).disabled(isChecking)
                        }
                    }
                }
                if let checkResult {
                    Text(checkResult).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(provider.needsKey ? "\(provider.title) API key" : "API key (optional)")
            } footer: {
                Text(provider.needsKey
                     ? "\(provider.keyHelp) Usage is billed to your \(provider.title) account."
                     : provider.keyHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    TextField(provider.defaultModel.isEmpty ? "llama-3.3-70b-versatile" : "Model",
                              text: $model)
                        .labelsHidden()
                        .onChange(of: model) { _, value in AISettings.setModel(value, for: provider) }
                        .onSubmit(turnOnIfReady)
                    if !provider.defaultModel.isEmpty {
                        Button("Reset") { model = provider.defaultModel }
                            .disabled(model == provider.defaultModel)
                    }
                }
            } header: {
                Text("Model")
            } footer: {
                Text(provider.defaultModel.isEmpty
                     ? "The model name, exactly as the service writes it."
                     : "Any model name \(provider.title) offers. The default, \(provider.defaultModel), is fast and cheap.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("AI")
    }

    private func save() {
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AIKeychain.save(key, for: provider) else {
            checkResult = "The key could not be saved to the Keychain."
            return
        }
        newKey = ""
        hasKey = true
        checkResult = nil
        turnOn()
    }

    /// Bring your own key means you want AI on — every AI action, not just this switch.
    private func turnOn() {
        app.features(in: .ai).forEach { app.setEnabled($0, true) }
    }

    /// A service without a key is set up once its address and model are in.
    private func turnOnIfReady() {
        if !provider.needsKey, AISettings.isConfigured(provider) { turnOn() }
    }

    private func check() {
        isChecking = true
        checkResult = "Checking…"
        Task { @MainActor in
            let result = await AIClient.complete(system: "Reply with the single word OK.", user: "Check")
            isChecking = false
            switch result {
            case .success: checkResult = provider.needsKey ? "The key works." : "It works."
                turnOnIfReady()
            case .failure(let error): checkResult = error.message
            }
        }
    }
}
