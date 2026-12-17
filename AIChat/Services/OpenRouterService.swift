import Foundation

/// `AIService` поверх OpenRouter (OpenAI-совместимый `chat/completions` со `stream: true`).
struct OpenRouterService: AIService {
    static let providerName = "OpenRouter"
    static let keyVariable = "OPENROUTER_API_KEY"

    let apiKey: String
    let model: String
    var endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
    private let streamer: SSEStreamer

    init(apiKey: String, model: String, session: URLSession) {
        self.apiKey = apiKey
        self.model = model
        self.streamer = SSEStreamer(session: session)
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        streamer.stream(
            request: { [self] in try makeRequest(messages: messages) },
            parseLine: ChatCompletionsSSE.events(fromLine:),
            httpError: ChatCompletionsSSE.httpError(status:body:)
        )
    }

    func makeRequest(messages: [AIMessage]) throws -> URLRequest {
        guard !apiKey.isEmpty else {
            throw AIServiceError.missingAPIKey(provider: Self.providerName, variable: Self.keyVariable)
        }
        return try ChatCompletionsSSE.makeRequest(endpoint: endpoint, apiKey: apiKey, model: model, messages: messages)
    }
}
