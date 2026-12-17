import Foundation

/// `AIService` поверх Groq (OpenAI-совместимый `chat/completions` со `stream: true`).
struct GroqService: AIService {
    static let providerName = "Groq"
    static let keyVariable = "GROQ_API_KEY"

    let apiKey: String
    let model: String
    var endpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
    private let streamer: SSEStreamer

    init(apiKey: String, model: String, session: URLSession) {
        self.apiKey = apiKey
        self.model = model
        self.streamer = SSEStreamer(session: session)
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        streamer.stream(
            request: { [self] in try makeRequest(messages: messages) },
            parseLine: GroqSSE.events(fromLine:),
            httpError: GroqSSE.httpError(status:body:)
        )
    }

    func makeRequest(messages: [AIMessage]) throws -> URLRequest {
        guard !apiKey.isEmpty else {
            throw AIServiceError.missingAPIKey(provider: Self.providerName, variable: Self.keyVariable)
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")

        let body = RequestBody(
            model: model,
            stream: true,
            messages: AIMessage.cleanedHistory(messages).map { .init(role: $0.role.rawValue, content: $0.text) }
        )
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    struct RequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let stream: Bool
        let messages: [Message]
    }
}

/// Разбор потока Groq: строки `data: {chunk}`, конец — `data: [DONE]`.
enum GroqSSE {
    static func events(fromLine line: String) throws -> [StreamEvent] {
        guard let payload = ssePayload(of: line) else { return [] }
        if payload == "[DONE]" { return [.finished] }

        let chunk: Chunk
        do {
            chunk = try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8))
        } catch {
            throw AIServiceError.invalidResponse
        }

        if let error = chunk.error {
            throw AIServiceError.stream(message: error.message ?? error.type ?? "неизвестная ошибка")
        }
        let choice = chunk.choices?.first
        if choice?.finishReason == "content_filter" { throw AIServiceError.refused }
        if let text = choice?.delta?.content, !text.isEmpty { return [.text(text)] }
        return [] // роль, служебные поля, finish_reason «stop» — конец придёт с [DONE]
    }

    static func httpError(status: Int, body: Data) -> AIServiceError {
        let details = try? JSONDecoder().decode(ErrorEnvelope.self, from: body).error
        switch status {
        case 401: return .invalidAPIKey
        case 429: return .rateLimited
        case 503: return .overloaded
        default:
            if details?.code == "invalid_api_key" { return .invalidAPIKey }
            let message = details?.message ?? HTTPURLResponse.localizedString(forStatusCode: status)
            return .http(status: status, message: message)
        }
    }

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta?
            let finishReason: String?

            enum CodingKeys: String, CodingKey {
                case delta
                case finishReason = "finish_reason"
            }
        }
        let choices: [Choice]?
        let error: ErrorDetails?
    }

    private struct ErrorEnvelope: Decodable { let error: ErrorDetails }

    private struct ErrorDetails: Decodable {
        let message: String?
        let type: String?
        let code: String?
    }
}
