import Foundation
import Testing
@testable import AIChat

struct OpenRouterTests {
    @Test func catalog() {
        #expect(AIProvider.openRouter.displayName == "OpenRouter")
        #expect(AIProvider.openRouter.models == [
            "google/gemma-4-26b-a4b-it:free",
            "z-ai/glm-5.3:free",
            "nvidia/nemotron-3.5-lightning:free",
            "nvidia/nemotron-3.5-super-vl:free",
        ])
        // Только бесплатные модели.
        #expect(AIProvider.openRouter.models.allSatisfy { $0.hasSuffix(":free") })
        #expect(AIProvider.openRouter.isAvailable)
        #expect(AIProvider.allCases.map(\.displayName) == ["Gemini", "Groq", "OpenRouter", "Anthropic"])
        #expect(ModelPicker.shortName("google/gemma-4-26b-a4b-it:free") == "gemma-4-26b-a4b-it:free")
    }

    @Test func requestShape() throws {
        let service = OpenRouterService(apiKey: "k", model: "google/gemma-4-26b-a4b-it:free", session: .shared)
        let request = try service.makeRequest(messages: [AIMessage(role: .user, text: "Q")])
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["model"] as? String == "google/gemma-4-26b-a4b-it:free")
        #expect(json["stream"] as? Bool == true)
    }

    @Test func missingKey() async {
        let service = OpenRouterService(apiKey: "", model: "m", session: .shared)
        await #expect(throws: AIServiceError.missingAPIKey(provider: "OpenRouter", variable: "OPENROUTER_API_KEY")) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Привет")]) {}
        }
    }

    @Test func routerUsesOpenRouter() {
        let router = ProviderRouter(keys: APIKeys(gemini: "", groq: "", openRouter: "", anthropic: ""), session: .shared, currentChoice: { .default })
        let service = router.service(for: ModelChoice(provider: .openRouter, model: "google/gemma-4-26b-a4b-it:free")) as? OpenRouterService
        #expect(service?.model == "google/gemma-4-26b-a4b-it:free")
    }

    @Test func processingCommentIgnored() throws {
        #expect(try ChatCompletionsSSE.events(fromLine: ": OPENROUTER PROCESSING") == [])
    }

    /// У OpenRouter `error.code` — число, а не строка.
    @Test func midStreamErrorWithNumericCode() {
        let line = #"data: {"id":"cmpl-1","object":"chat.completion.chunk","error":{"code":502,"message":"Provider disconnected unexpectedly"},"choices":[{"index":0,"delta":{"content":""},"finish_reason":"error"}]}"#
        #expect(throws: AIServiceError.stream(message: "Provider disconnected unexpectedly")) {
            try ChatCompletionsSSE.events(fromLine: line)
        }
    }

    @Test func httpErrorWithNumericCodeKeepsMessage() {
        let body = Data(#"{"error":{"code":402,"message":"Insufficient credits"}}"#.utf8)
        #expect(ChatCompletionsSSE.httpError(status: 402, body: body) == .http(status: 402, message: "Insufficient credits"))
    }
}
