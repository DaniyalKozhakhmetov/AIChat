import Foundation

/// `AIService` поверх Gemini API (`streamGenerateContent` с SSE).
struct GeminiService: AIService {
    static let providerName = "Gemini"
    static let keyVariable = "GEMINI_API_KEY"
    static let defaultModel = "gemini-3.8-flash"

    /// Сессия для запросов: таймаут ожидания очередной порции данных — 120 с.
    static func makeSession(timeout: TimeInterval = 120) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    let apiKey: String
    let model: String
    var baseURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
    private let streamer: SSEStreamer

    init(apiKey: String, model: String, session: URLSession) {
        self.apiKey = apiKey
        self.model = model
        self.streamer = SSEStreamer(session: session)
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        streamer.stream(
            request: { [self] in try makeRequest(messages: messages) },
            parseLine: GeminiSSE.events(fromLine:),
            httpError: GeminiSSE.httpError(status:body:)
        )
    }

    func makeRequest(messages: [AIMessage]) throws -> URLRequest {
        guard !apiKey.isEmpty else {
            throw AIServiceError.missingAPIKey(provider: Self.providerName, variable: Self.keyVariable)
        }
        var components = URLComponents(
            url: baseURL.appendingPathComponent("\(model):streamGenerateContent"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "alt", value: "sse")]
        guard let url = components?.url else { throw AIServiceError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")

        let contents = AIMessage.cleanedHistory(messages).map { message in
            RequestBody.Content(
                role: message.role == .user ? "user" : "model",
                parts: [.init(text: message.text)]
            )
        }
        request.httpBody = try JSONEncoder().encode(RequestBody(contents: contents))
        return request
    }

    struct RequestBody: Encodable {
        struct Content: Encodable {
            struct Part: Encodable { let text: String }
            let role: String
            let parts: [Part]
        }
        let contents: [Content]
    }
}

/// Разбор потока Gemini: каждая строка `data:` — отдельный `GenerateContentResponse`.
enum GeminiSSE {
    /// Причины завершения, означающие отказ модели отвечать.
    private static let refusalReasons: Set<String> = [
        "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "RECITATION", "SPII",
    ]

    static func events(fromLine line: String) throws -> [StreamEvent] {
        guard let payload = ssePayload(of: line) else { return [] }

        let response: Response
        do {
            response = try JSONDecoder().decode(Response.self, from: Data(payload.utf8))
        } catch {
            throw AIServiceError.invalidResponse
        }

        if let error = response.error {
            throw AIServiceError.stream(message: error.message ?? error.status ?? "неизвестная ошибка")
        }
        if response.promptFeedback?.blockReason != nil {
            throw AIServiceError.refused
        }

        var events: [StreamEvent] = []
        let candidate = response.candidates?.first
        let text = (candidate?.content?.parts ?? [])
            .filter { $0.thought != true } // «мысли» модели не показываем
            .compactMap(\.text)
            .joined()
        if !text.isEmpty { events.append(.text(text)) }

        if let reason = candidate?.finishReason {
            if refusalReasons.contains(reason) { throw AIServiceError.refused }
            events.append(.finished)
        }
        return events
    }

    static func httpError(status: Int, body: Data) -> AIServiceError {
        let details = try? JSONDecoder().decode(ErrorEnvelope.self, from: body).error
        let reasons = details?.details?.compactMap(\.reason) ?? []
        // 403 PERMISSION_DENIED бывает и с верным ключом (API выключен, ограничения ключа) —
        // тогда показываем причину от Google, а не «неверный ключ».
        if reasons.contains("API_KEY_INVALID") || status == 401 {
            return .invalidAPIKey
        }
        switch status {
        case 429: return .rateLimited
        case 503: return .overloaded
        default:
            let message = details?.message ?? HTTPURLResponse.localizedString(forStatusCode: status)
            return .http(status: status, message: message)
        }
    }

    private struct Response: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                    let thought: Bool?
                }
                let parts: [Part]?
            }
            let content: Content?
            let finishReason: String?
        }
        struct PromptFeedback: Decodable { let blockReason: String? }

        let candidates: [Candidate]?
        let promptFeedback: PromptFeedback?
        let error: ErrorDetails?
    }

    private struct ErrorEnvelope: Decodable { let error: ErrorDetails }

    private struct ErrorDetails: Decodable {
        struct Detail: Decodable { let reason: String? }
        let message: String?
        let status: String?
        let details: [Detail]?
    }
}
