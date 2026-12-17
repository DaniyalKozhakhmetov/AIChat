import Foundation

/// `AIService` поверх Anthropic Messages API со streaming (Server-Sent Events).
struct AnthropicService: AIService {
    static let providerName = "Anthropic"
    static let keyVariable = "ANTHROPIC_API_KEY"

    let apiKey: String
    let model: String
    var maxTokens = 16_000
    var endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    var apiVersion = "2026-10-21"
    private let streamer: SSEStreamer

    init(apiKey: String, model: String, session: URLSession) {
        self.apiKey = apiKey
        self.model = model
        self.streamer = SSEStreamer(session: session)
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        streamer.stream(
            request: { [self] in try makeRequest(messages: messages) },
            parseLine: AnthropicSSE.events(fromLine:),
            httpError: AnthropicSSE.httpError(status:body:)
        )
    }

    func makeRequest(messages: [AIMessage]) throws -> URLRequest {
        guard !apiKey.isEmpty else {
            throw AIServiceError.missingAPIKey(provider: Self.providerName, variable: Self.keyVariable)
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        // Если модель откажется отвечать, API сам повторит запрос на подходящей модели.
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")

        let body = RequestBody(
            model: model,
            maxTokens: maxTokens,
            stream: true,
            fallbacks: "default",
            messages: Self.prepare(messages)
        )
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    static func prepare(_ messages: [AIMessage]) -> [RequestBody.Message] {
        AIMessage.cleanedHistory(messages).map { .init(role: $0.role.rawValue, content: $0.text) }
    }

    struct RequestBody: Encodable {
        struct Message: Encodable, Equatable {
            let role: String
            let content: String
        }

        let model: String
        let maxTokens: Int
        let stream: Bool
        let fallbacks: String
        let messages: [Message]

        enum CodingKeys: String, CodingKey {
            case model
            case maxTokens = "max_tokens"
            case stream
            case fallbacks
            case messages
        }
    }
}

/// Разбор потока событий Anthropic Messages API.
enum AnthropicSSE {
    /// Разбирает одну строку SSE. Ошибки и отказ модели приходят как `AIServiceError`.
    static func events(fromLine line: String) throws -> [StreamEvent] {
        guard let payload = ssePayload(of: line) else { return [] }

        let event: APIEvent
        do {
            event = try JSONDecoder().decode(APIEvent.self, from: Data(payload.utf8))
        } catch {
            throw AIServiceError.invalidResponse
        }

        switch event.type {
        case "content_block_delta":
            if event.delta?.type == "text_delta", let text = event.delta?.text, !text.isEmpty {
                return [.text(text)]
            }
            return [] // thinking и прочие служебные блоки не показываем
        case "message_delta":
            if event.delta?.stopReason == "refusal" { throw AIServiceError.refused }
            return []
        case "message_stop":
            return [.finished]
        case "error":
            throw apiError(type: event.error?.type, message: event.error?.message)
        default:
            return [] // message_start, content_block_start/stop, ping и новые типы
        }
    }

    /// Ошибка по HTTP-ответу с кодом не 2xx.
    static func httpError(status: Int, body: Data) -> AIServiceError {
        let details = try? JSONDecoder().decode(ErrorEnvelope.self, from: body).error
        switch status {
        case 401:
            return .invalidAPIKey
        case 429:
            return .rateLimited
        case 529:
            return .overloaded
        default:
            let message = details?.message ?? HTTPURLResponse.localizedString(forStatusCode: status)
            return .http(status: status, message: message)
        }
    }

    private static func apiError(type: String?, message: String?) -> AIServiceError {
        switch type ?? "" {
        case "authentication_error": .invalidAPIKey
        case "rate_limit_error": .rateLimited
        case "overloaded_error": .overloaded
        default: .stream(message: message ?? type ?? "неизвестная ошибка")
        }
    }

    private struct APIEvent: Decodable {
        struct Delta: Decodable {
            let type: String?
            let text: String?
            let stopReason: String?

            enum CodingKeys: String, CodingKey {
                case type
                case text
                case stopReason = "stop_reason"
            }
        }

        let type: String
        let delta: Delta?
        let error: ErrorDetails?
    }

    private struct ErrorEnvelope: Decodable {
        let error: ErrorDetails
    }

    private struct ErrorDetails: Decodable {
        let type: String?
        let message: String?
    }
}
