import Foundation

/// OpenAI-совместимый `chat/completions` со `stream: true` (Groq, OpenRouter):
/// сборка запроса, разбор строк `data: {chunk}` до `data: [DONE]`, перевод HTTP-ошибок.
enum ChatCompletionsSSE {
    static func makeRequest(endpoint: URL, apiKey: String, model: String, messages: [AIMessage]) throws -> URLRequest {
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

    static func events(fromLine line: String) throws -> [StreamEvent] {
        guard let payload = ssePayload(of: line) else { return [] } // в т. ч. `: OPENROUTER PROCESSING`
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

    struct RequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let stream: Bool
        let messages: [Message]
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
        /// У Groq — строка (`invalid_api_key`), у OpenRouter — число (HTTP-код).
        let code: String?

        enum CodingKeys: String, CodingKey { case message, type, code }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            message = try? container.decodeIfPresent(String.self, forKey: .message)
            type = try? container.decodeIfPresent(String.self, forKey: .type)
            if let text = try? container.decodeIfPresent(String.self, forKey: .code) {
                code = text
            } else if let number = try? container.decodeIfPresent(Int.self, forKey: .code) {
                code = String(number)
            } else {
                code = nil
            }
        }
    }
}
