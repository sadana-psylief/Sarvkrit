import XCTest
@testable import Sarvkrit

final class AIRequestsTests: XCTestCase {

    // MARK: - What the settings say is sent

    func testThePrivacyNoteNamesWhoGetsTheText() {
        for provider in AIProvider.allCases where provider != .custom {
            XCTAssertTrue(AIPrivacyNote.text(for: provider, address: "").contains("straight to \(provider.title)"))
        }
        XCTAssertTrue(AIPrivacyNote.text(for: .custom, address: "localhost:11434/v1")
            .contains("straight to localhost."))
        XCTAssertTrue(AIPrivacyNote.text(for: .custom, address: "")
            .contains("straight to the service you enter below"))
    }

    /// The README and the AI settings list what a request contains. Anything new here has to be
    /// added there first.
    func testARequestContainsOnlyWhatThePrivacyTextLists() throws {
        for provider in AIProvider.allCases {
            let request = AIRequests.request(
                provider: provider, endpoint: URL(string: "https://example.com")!, apiKey: "key",
                model: provider.defaultModel, system: "instruction", user: "selection")
            let body = try XCTUnwrap(
                JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            let fields = Set(body.keys)
            XCTAssertTrue(fields.isSubset(of: ["model", "messages", "system", "max_tokens",
                                               "reasoning", "reasoning_effort", "output_config"]),
                          "\(provider): \(fields)")
            let headers = Set((request.allHTTPHeaderFields ?? [:]).keys.map { $0.lowercased() })
            XCTAssertTrue(headers.isSubset(of: ["content-type", "authorization", "x-api-key",
                                                "anthropic-version", "x-title"]),
                          "\(provider): \(headers)")
        }
    }
    private func json(_ object: Any) -> Data { try! JSONSerialization.data(withJSONObject: object) }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func request(_ provider: AIProvider, model: String? = nil) -> URLRequest {
        AIRequests.request(provider: provider,
                           endpoint: provider.fixedEndpoint ?? URL(string: "http://localhost:11434/v1/chat/completions")!,
                           apiKey: "sk-test", model: model ?? provider.defaultModel,
                           system: "Fix it", user: "teh text")
    }

    private func parse(_ provider: AIProvider, _ status: Int, _ object: Any) -> Result<String, AIError> {
        AIRequests.parse(provider: provider, status: status, data: json(object))
    }

    func testOpenRouterIsTheDefaultWithAFastCheapModel() {
        XCTAssertEqual(AIProvider.default, .openRouter)
        XCTAssertEqual(AIProvider.openRouter.defaultModel, "openai/gpt-oss-120b:nitro")
        XCTAssertEqual(AIProvider.anthropic.defaultModel, "claude-haiku-5-5")
        XCTAssertEqual(AIProvider.openAI.defaultModel, "gpt-5.4-nano")
        XCTAssertEqual(AIProvider.gemini.defaultModel, "gemini-3.1-flash-lite")
        XCTAssertEqual(AIProvider.custom.defaultModel, "")
    }

    // MARK: Gemini and Other

    func testGeminiUsesItsOpenAICompatibleAddress() throws {
        let request = request(.gemini)
        XCTAssertEqual(request.url?.absoluteString,
                       "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer sk-test")
        XCTAssertEqual(try body(request)["reasoning_effort"] as? String, "low")
    }

    func testOtherServiceSendsNoKeyWhenThereIsNone() throws {
        let request = AIRequests.request(provider: .custom,
                                         endpoint: URL(string: "http://localhost:11434/v1/chat/completions")!,
                                         apiKey: nil, model: "llama3.2", system: "s", user: "u")
        XCTAssertNil(request.value(forHTTPHeaderField: "authorization"))
        XCTAssertNil(try body(request)["reasoning_effort"])
        XCTAssertNil(try body(request)["reasoning"])
        XCTAssertEqual(try body(request)["model"] as? String, "llama3.2")
        XCTAssertFalse(AIProvider.custom.needsKey)
        XCTAssertTrue(AIProvider.gemini.needsKey)
    }

    func testOtherServiceAnswersAreReadLikeOpenAI() {
        XCTAssertEqual(parse(.custom, 200, ["choices": [["message": ["content": " Hi "]]]]), .success("Hi"))
    }

    func testTheWebAddressYouTypeBecomesTheChatAddress() {
        func endpoint(_ text: String) -> String? { AIRequests.chatEndpoint(from: text)?.absoluteString }
        XCTAssertEqual(endpoint("https://api.groq.com/openai/v1"), "https://api.groq.com/openai/v1/chat/completions")
        XCTAssertEqual(endpoint(" https://api.mistral.ai/v1/ "), "https://api.mistral.ai/v1/chat/completions")
        XCTAssertEqual(endpoint("https://api.deepseek.com/chat/completions"), "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(endpoint("api.deepseek.com"), "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(endpoint("localhost:11434/v1"), "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(endpoint("http://127.0.0.1:1234/v1"), "http://127.0.0.1:1234/v1/chat/completions")
        XCTAssertEqual(endpoint("http://my-mac.local:11434/v1"), "http://my-mac.local:11434/v1/chat/completions")
        // Another Mac on the local network.
        XCTAssertEqual(endpoint("192.168.1.20:1234/v1"), "http://192.168.1.20:1234/v1/chat/completions")
        XCTAssertEqual(endpoint("http://10.0.0.5:11434/v1"), "http://10.0.0.5:11434/v1/chat/completions")
        XCTAssertEqual(endpoint("http://172.20.0.2/v1"), "http://172.20.0.2/v1/chat/completions")
    }

    func testAKeyNeverGoesOverPlainHttpToTheInternet() {
        XCTAssertNil(AIRequests.chatEndpoint(from: "http://api.groq.com/openai/v1"))
        XCTAssertNil(AIRequests.chatEndpoint(from: "http://8.8.8.8/v1"))
        XCTAssertNil(AIRequests.chatEndpoint(from: "http://172.32.0.1/v1"), "outside the private range")
        XCTAssertNil(AIRequests.chatEndpoint(from: "ftp://example.com"))
        XCTAssertNil(AIRequests.chatEndpoint(from: ""))
        XCTAssertNil(AIRequests.chatEndpoint(from: "not an address"))
    }

    func testAnthropicUsesItsOwnHeadersAndShape() throws {
        let request = request(.anthropic)
        XCTAssertEqual(request.url?.host, "api.anthropic.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "sk-test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), AIRequests.anthropicVersion)
        XCTAssertNil(request.value(forHTTPHeaderField: "authorization"))
        let body = try body(request)
        XCTAssertEqual(body["system"] as? String, "Fix it")
        XCTAssertEqual(body["messages"] as? [[String: String]], [["role": "user", "content": "teh text"]])
        let sonnet = try self.body(self.request(.anthropic, model: "claude-sonnet-5-5"))
        XCTAssertEqual((sonnet["output_config"] as? [String: String])?["effort"], "low")
    }

    func testOpenRouterAndOpenAIUseBearerAndChatMessages() throws {
        for provider in [AIProvider.openRouter, .openAI] {
            let request = request(provider)
            XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer sk-test")
            XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"), "\(provider)")
            XCTAssertTrue(request.url?.path.hasSuffix("/chat/completions") == true)
            XCTAssertEqual(try body(request)["messages"] as? [[String: String]],
                           [["role": "system", "content": "Fix it"], ["role": "user", "content": "teh text"]])
        }
    }

    func testOpenRouterAsksForLowReasoning() throws {
        XCTAssertEqual((try body(request(.openRouter))["reasoning"] as? [String: String])?["effort"], "low")
        XCTAssertEqual(request(.openRouter).url?.host, "openrouter.ai")
    }

    func testOpenAIOnlySendsReasoningEffortToReasoningModels() throws {
        XCTAssertEqual(try body(request(.openAI, model: "gpt-5.4-nano"))["reasoning_effort"] as? String, "low")
        XCTAssertEqual(try body(request(.openAI, model: "o4-mini"))["reasoning_effort"] as? String, "low")
        XCTAssertNil(try body(request(.openAI, model: "gpt-4.1-mini"))["reasoning_effort"])
        XCTAssertFalse(AIRequests.takesReasoningEffort("omni-moderation"))
        // Chat variants don't reason; pro ones take only "high".
        XCTAssertFalse(AIRequests.takesReasoningEffort("gpt-5-chat-latest"))
        XCTAssertFalse(AIRequests.takesReasoningEffort("gpt-5-pro"))
    }

    func testAnthropicSendsEffortOnlyToModelsThatTakeIt() throws {
        XCTAssertTrue(AIRequests.anthropicTakesEffort("claude-opus-4-6"))
        XCTAssertTrue(AIRequests.anthropicTakesEffort("claude-sonnet-5-5"))
        XCTAssertTrue(AIRequests.anthropicTakesEffort("claude-opus-5-5"))
        XCTAssertFalse(AIRequests.anthropicTakesEffort("claude-sonnet-4-5"))
        XCTAssertFalse(AIRequests.anthropicTakesEffort("claude-sonnet-4-5-20250929"))
        XCTAssertFalse(AIRequests.anthropicTakesEffort("claude-haiku-4-5"))
        XCTAssertFalse(AIRequests.anthropicTakesEffort("claude-haiku-5-5"))
        XCTAssertNil(try body(request(.anthropic, model: "claude-haiku-4-5"))["output_config"])
    }

    func testGeminiSendsReasoningEffortOnlyToThinkingModels() throws {
        XCTAssertTrue(AIRequests.geminiTakesReasoningEffort("gemini-2.5-flash"))
        XCTAssertTrue(AIRequests.geminiTakesReasoningEffort("gemini-3.1-flash-lite"))
        XCTAssertFalse(AIRequests.geminiTakesReasoningEffort("gemini-2.0-flash"))
        XCTAssertNil(try body(request(.gemini, model: "gemini-2.0-flash"))["reasoning_effort"])
    }

    func testNoSamplingParametersAreSent() throws {
        for provider in AIProvider.allCases { XCTAssertNil(try body(request(provider))["temperature"]) }
    }

    func testAnthropicAnswerIsTheTextBlocksWithoutThinking() {
        let body: [String: Any] = ["stop_reason": "end_turn",
                                   "content": [["type": "thinking", "thinking": ""],
                                               ["type": "text", "text": "  Fixed.\n"]]]
        XCTAssertEqual(try parse(.anthropic, 200, body).get(), "Fixed.")
    }

    func testChatAnswerIsTheFirstChoice() {
        let body: [String: Any] = ["choices": [["finish_reason": "stop",
                                                "message": ["role": "assistant", "content": " Fixed. "]]]]
        XCTAssertEqual(try parse(.openRouter, 200, body).get(), "Fixed.")
        XCTAssertEqual(try parse(.openAI, 200, body).get(), "Fixed.")
    }

    func testRefusalsAreErrorsNotAnswers() {
        XCTAssertEqual(parse(.anthropic, 200, ["stop_reason": "refusal", "content": []]), .failure(.refused))
        XCTAssertEqual(parse(.openAI, 200, ["choices": [["finish_reason": "content_filter",
                                                         "message": ["content": ""]]]]), .failure(.refused))
    }

    func testEmptyAnswersAreErrors() {
        XCTAssertEqual(parse(.anthropic, 200, ["content": []]), .failure(.empty))
        XCTAssertEqual(parse(.openRouter, 200, ["choices": []]), .failure(.empty))
    }

    func testOpenRouterErrorInsideASuccessIsAnError() {
        XCTAssertEqual(parse(.openRouter, 200, ["error": ["code": 502, "message": "down"]]), .failure(.busy))
    }

    func testErrorsAreToldApart() {
        let cases: [(AIProvider, Int, [String: Any], AIError)] = [
            (.anthropic, 401, ["type": "authentication_error"], .badKey),
            (.openAI, 401, ["type": "invalid_request_error"], .badKey),
            (.openRouter, 403, ["code": 403], .badKey),
            (.openRouter, 402, ["code": 402], .noCredit),
            (.openAI, 429, ["type": "insufficient_quota"], .noCredit),
            (.anthropic, 400, ["type": "billing_error"], .noCredit),
            (.openAI, 429, ["type": "requests"], .rateLimited),
            (.anthropic, 529, ["type": "overloaded_error"], .busy),
            (.openRouter, 502, ["code": 502], .busy),
            (.openRouter, 408, ["code": 408], .timedOut),
            (.anthropic, 400, ["type": "invalid_request_error"], .other("invalid_request_error")),
        ]
        for (provider, status, error, expected) in cases {
            XCTAssertEqual(parse(provider, status, ["error": error]), .failure(expected), "\(provider) \(status)")
        }
    }

    func testAnErrorWithoutABodyStillSaysTheStatus() {
        XCTAssertEqual(AIRequests.parse(provider: .openAI, status: 418, data: Data()), .failure(.other("HTTP 418")))
    }

    /// Without this macOS refuses plain http to an address like 127.0.0.1, so a model on this
    /// Mac can't be reached.
    func testTheAppAllowsPlainHttpOnTheLocalNetworkOnly() throws {
        let security = try XCTUnwrap(Bundle(for: AIFeature.self)
            .object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any])
        XCTAssertEqual(security["NSAllowsLocalNetworking"] as? Bool, true)
        XCTAssertNil(security["NSAllowsArbitraryLoads"])
    }

    func testNetworkProblemsSayNoInternetOrTimeout() {
        XCTAssertEqual(AIRequests.error(for: URLError(.notConnectedToInternet)), .noInternet)
        XCTAssertEqual(AIRequests.error(for: URLError(.timedOut)), .timedOut)
    }
}
