import Foundation

/// What went wrong talking to the AI, in words a person can act on.
enum AIError: Error, Equatable {
    case noKey
    case noAddress
    case noModel
    case badKey
    case noCredit
    case rateLimited
    case busy
    case noInternet
    case timedOut
    case refused
    case empty
    case other(String)

    var message: String {
        switch self {
        case .noKey: return "Add your API key in AI settings."
        case .noAddress: return "Add your AI service's web address in AI settings."
        case .noModel: return "Add a model name in AI settings."
        case .badKey: return "Your API key was not accepted. Check it in AI settings."
        case .noCredit: return "Your AI account has no credit left."
        case .rateLimited: return "Too many AI requests. Wait a moment and try again."
        case .busy: return "The AI service is busy. Try again in a moment."
        case .noInternet: return "No internet connection."
        case .timedOut: return "The AI took too long to answer. Try again."
        case .refused: return "The AI declined this request."
        case .empty: return "The AI sent back an empty answer."
        case .other(let detail): return "The AI request failed: \(detail)"
        }
    }
}

/// The services you can bring your own key for.
enum AIProvider: String, CaseIterable, Identifiable {
    case openRouter
    case anthropic
    case openAI
    case gemini
    /// Any service that speaks OpenAI's chat-completions: Groq, Mistral, DeepSeek, or a model
    /// on your own Mac with Ollama or LM Studio. You give its web address.
    case custom

    static let `default` = AIProvider.openRouter
    var id: String { rawValue }

    var title: String {
        switch self {
        case .openRouter: return "OpenRouter"
        case .anthropic: return "Anthropic"
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .custom: return "Other (OpenAI-compatible)"
        }
    }

    /// Fast and cheap for short rewrites and questions. `:nitro` makes OpenRouter pick its
    /// fastest provider for the model. Other services have no default: you name the model.
    var defaultModel: String {
        switch self {
        case .openRouter: return "openai/gpt-oss-120b:nitro"
        case .anthropic: return "claude-haiku-5-5"
        case .openAI: return "gpt-5.4-nano"
        case .gemini: return "gemini-3.1-flash-lite"
        case .custom: return ""
        }
    }

    /// Local services like Ollama take no key.
    var needsKey: Bool { self != .custom }

    var keyPlaceholder: String {
        switch self {
        case .openRouter: return "sk-or-…"
        case .anthropic: return "sk-ant-…"
        case .openAI: return "sk-…"
        case .gemini: return "AIza…"
        case .custom: return "API key"
        }
    }

    var keyHelp: String {
        switch self {
        case .openRouter: return "Create one at openrouter.ai → Keys."
        case .anthropic: return "Create one at console.anthropic.com → API Keys."
        case .openAI: return "Create one at platform.openai.com → API keys."
        case .gemini: return "Create one at aistudio.google.com → Get API key."
        case .custom: return "Only if the service asks for one. Ollama and LM Studio don't."
        }
    }

    /// nil for `.custom`, whose address you type.
    var fixedEndpoint: URL? {
        switch self {
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .anthropic: return URL(string: "https://api.anthropic.com/v1/messages")!
        case .openAI: return URL(string: "https://api.openai.com/v1/chat/completions")!
        case .gemini:
            return URL(string: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")!
        case .custom: return nil
        }
    }
}

/// Each service's request and response, as pure functions so every case is a test.
///
/// Anthropic has its own Messages API; every other service shares the chat-completions shape.
enum AIRequests {
    static let anthropicVersion = "2026-10-21"

    static func request(provider: AIProvider, endpoint: URL, apiKey: String?, model: String,
                        system: String, user: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: AIClient.timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        var body: [String: Any] = ["model": model]
        switch provider {
        case .anthropic:
            request.setValue(apiKey ?? "", forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            body["max_tokens"] = 16_000
            // Low effort: short rewrites and questions, where speed is the point. Older models
            // reject the field, so only the ones that take it get it.
            if anthropicTakesEffort(model) { body["output_config"] = ["effort": "low"] }
            body["system"] = system
            body["messages"] = [["role": "user", "content": user]]

        case .openRouter, .openAI, .gemini, .custom:
            if let apiKey, !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization")
            }
            body["messages"] = [["role": "system", "content": system],
                                ["role": "user", "content": user]]
            if provider == .openRouter {
                request.setValue("Sarvkrit", forHTTPHeaderField: "x-title")
                // OpenRouter maps this onto each model's own setting, and ignores it for models
                // that don't reason.
                body["reasoning"] = ["effort": "low"]
            } else if (provider == .openAI && takesReasoningEffort(model))
                        || (provider == .gemini && geminiTakesReasoningEffort(model)) {
                // Rejected by models that don't reason, so only those get it. Other services
                // are left alone: what they accept varies.
                body["reasoning_effort"] = "low"
            }
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Claude models from 4.6 on, except Haiku: "claude-opus-4-6", "claude-sonnet-5-5".
    static func anthropicTakesEffort(_ model: String) -> Bool {
        let name = model.lowercased()
        guard name.hasPrefix("claude-"), !name.contains("haiku") else { return false }
        let numbers = name.split(separator: "-").compactMap { Int($0) }.filter { $0 < 100 }
        guard let major = numbers.first else { return false }
        let minor = numbers.dropFirst().first ?? 0
        return major > 4 || (major == 4 && minor >= 6)
    }

    /// Gemini models that think: 2.5 and later.
    static func geminiTakesReasoningEffort(_ model: String) -> Bool {
        let name = model.lowercased().replacingOccurrences(of: "models/", with: "")
        guard name.hasPrefix("gemini-") else { return false }
        let version = name.dropFirst("gemini-".count).prefix { $0.isNumber || $0 == "." }
        return (Double(version) ?? 0) >= 2.5
    }

    /// The chat-completions address from what you type: "https://api.groq.com/openai/v1",
    /// "localhost:11434/v1" or the full ".../chat/completions" all work. Plain http only for
    /// this Mac or the local network, so a key never crosses the internet unencrypted.
    static func chatEndpoint(from address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") {
            let host = URL(string: "http://" + text)?.host ?? ""
            text = (isLocal(host: host) ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        if !text.lowercased().hasSuffix("/chat/completions") { text += "/chat/completions" }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty else { return nil }
        switch scheme {
        case "https": return url
        case "http": return isLocal(host: host) ? url : nil
        default: return nil
        }
    }

    /// This Mac or the local network: localhost, `.local` names, and private addresses.
    static func isLocal(host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if ["localhost", "::1"].contains(host) || host.hasSuffix(".local") { return true }
        if host.hasPrefix("fe80:") || host.hasPrefix("fd") && host.contains(":") { return true }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, host.split(separator: ".").count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (127, _), (10, _), (192, 168): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    /// OpenAI's reasoning models: the gpt-5 family and the o-series — except the chat variants,
    /// which don't reason, and the pro ones, which take only "high".
    static func takesReasoningEffort(_ model: String) -> Bool {
        let name = model.lowercased()
        if name.contains("-chat") || name.contains("-pro") { return false }
        if name.hasPrefix("gpt-5") { return true }
        guard name.hasPrefix("o"), name.count > 1 else { return false }
        return name.dropFirst().first?.isNumber == true
    }

    /// The answer's text, or why there is none. Branches on status and error type only — the
    /// services' own messages are for people and may change.
    static func parse(provider: AIProvider, status: Int, data: Data) -> Result<String, AIError> {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else { return .failure(error(status: status, json: json)) }

        let text: String
        switch provider {
        case .anthropic:
            if json?["stop_reason"] as? String == "refusal" { return .failure(.refused) }
            // Thinking blocks come first and are empty; only text blocks are the answer.
            text = (json?["content"] as? [[String: Any]] ?? [])
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
        case .openRouter, .openAI, .gemini, .custom:
            // OpenRouter can answer 200 with an error inside, when the model's provider failed.
            if json?["error"] != nil { return .failure(error(status: 502, json: json)) }
            let choice = (json?["choices"] as? [[String: Any]])?.first
            if choice?["finish_reason"] as? String == "content_filter" { return .failure(.refused) }
            text = (choice?["message"] as? [String: Any])?["content"] as? String ?? ""
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .failure(.empty) : .success(trimmed)
    }

    private static func error(status: Int, json: [String: Any]?) -> AIError {
        let error = json?["error"] as? [String: Any]
        let type = (error?["type"] as? String) ?? (error?["code"] as? String)
        switch (status, type) {
        case (_, "insufficient_quota"), (_, "billing_error"), (402, _): return .noCredit
        case (401, _), (403, _): return .badKey
        case (429, _): return .rateLimited
        case (408, _), (504, _): return .timedOut
        case (500, _), (502, _), (503, _), (529, _): return .busy
        default: return .other(type ?? "HTTP \(status)")
        }
    }

    static func error(for urlError: URLError) -> AIError {
        switch urlError.code {
        case .timedOut: return .timedOut
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed:
            return .noInternet
        default: return .other(urlError.localizedDescription)
        }
    }
}

/// Sends a system prompt and some text to the chosen service, and returns the text that comes
/// back. The one function the AI features share. Settings and key are read on every call, so
/// a change in settings takes effect on the next request.
enum AIClient {
    static let timeout: TimeInterval = 60

    static func complete(system: String, user: String,
                         session: URLSession = .shared) async -> Result<String, AIError> {
        let provider = AISettings.provider
        let key = AIKeychain.load(for: provider)
        if provider.needsKey, (key ?? "").isEmpty { return .failure(.noKey) }
        guard let endpoint = AISettings.endpoint(for: provider) else { return .failure(.noAddress) }
        let model = AISettings.model(for: provider)
        guard !model.isEmpty else { return .failure(.noModel) }
        let request = AIRequests.request(provider: provider, endpoint: endpoint, apiKey: key,
                                         model: model, system: system, user: user)
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return AIRequests.parse(provider: provider, status: status, data: data)
        } catch let urlError as URLError {
            return .failure(AIRequests.error(for: urlError))
        } catch {
            return .failure(.other(error.localizedDescription))
        }
    }
}

/// The AI settings that are not secret.
enum AISettings {
    private static let providerKey = "ai.provider"

    static var provider: AIProvider {
        get {
            UserDefaults.standard.string(forKey: providerKey).flatMap(AIProvider.init(rawValue:))
                ?? .default
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: providerKey) }
    }

    /// Each service keeps its own model, so switching back and forth loses nothing.
    static func model(for provider: AIProvider) -> String {
        let saved = UserDefaults.standard.string(forKey: "ai.model.\(provider.rawValue)") ?? ""
        let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? provider.defaultModel : trimmed
    }

    /// The default is not saved, so a later, better default reaches you.
    static func setModel(_ model: String, for provider: AIProvider) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed == provider.defaultModel ? "" : model,
                                  forKey: "ai.model.\(provider.rawValue)")
    }

    private static let customAddressKey = "ai.custom.address"

    /// What you typed for the Other service, as typed.
    static var customAddress: String {
        get { UserDefaults.standard.string(forKey: customAddressKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: customAddressKey) }
    }

    static func endpoint(for provider: AIProvider) -> URL? {
        provider.fixedEndpoint ?? AIRequests.chatEndpoint(from: customAddress)
    }

    /// Everything a request needs is set: a key where one is needed, an address and a model.
    static func isConfigured(_ provider: AIProvider) -> Bool {
        (!provider.needsKey || AIKeychain.hasKey(for: provider))
            && endpoint(for: provider) != nil && !model(for: provider).isEmpty
    }
}
