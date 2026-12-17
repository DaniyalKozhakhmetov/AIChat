import Foundation

/// `AIService` поверх Anthropic Messages API со streaming (Server-Sent Events).
struct AnthropicService: AIService {
    struct Configuration: Sendable {
        var apiKey: String
        var model: String
        var maxTokens: Int = 16_000
        var endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
        var apiVersion = "2026-10-21"
        /// Время ожидания очередной порции данных.
        var timeout: TimeInterval = 120

        static let defaultModel = "claude-opus-5-5"

        /// Ключ — из обфусцированного значения, которое фаза сборки генерирует
        /// из Secrets.xcconfig; модель — из Info.plist.
        static func fromBundle(_ bundle: Bundle = .main) -> Configuration {
            Configuration(
                apiKey: ObfuscatedKey.anthropic.reveal(),
                model: value(for: "AnthropicModel", in: bundle) ?? defaultModel
            )
        }

        private static func value(for key: String, in bundle: Bundle) -> String? {
            guard let raw = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // Пустое значение или неподставленная переменная сборки — значения нет.
            if value.isEmpty || value.hasPrefix("$(") { return nil }
            return value
        }
    }

    let configuration: Configuration
    private let session: URLSession

    init(configuration: Configuration, session: URLSession? = nil) {
        self.configuration = configuration
        self.session = session ?? Self.makeSession(timeout: configuration.timeout)
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(messages: messages, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.normalize(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Запрос

    private func run(
        messages: [AIMessage],
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        guard !configuration.apiKey.isEmpty else { throw AIServiceError.missingAPIKey }

        let request = try makeRequest(messages: messages)
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIServiceError.invalidResponse }

        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > 64_000 { break }
            }
            throw AnthropicSSE.httpError(status: http.statusCode, body: body)
        }

        // Каждое событие Anthropic — одна строка `data: {json}` со своим `type`,
        // поэтому строки разбираются по одной (AsyncLineSequence пропускает пустые строки).
        var finished = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            switch try AnthropicSSE.event(fromLine: line) {
            case .text(let chunk):
                continuation.yield(chunk)
            case .messageStop:
                finished = true
            case .ignored:
                break
            }
            if finished { break }
        }
        try Task.checkCancellation()
        guard finished else {
            throw AIServiceError.stream(message: "соединение оборвалось до конца ответа")
        }
    }

    func makeRequest(messages: [AIMessage]) throws -> URLRequest {
        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(configuration.apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
        // Если модель откажется отвечать, API сам повторит запрос на подходящей модели.
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")

        let body = RequestBody(
            model: configuration.model,
            maxTokens: configuration.maxTokens,
            stream: true,
            fallbacks: "default",
            messages: Self.prepare(messages)
        )
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// Убирает пустые сообщения, склеивает подряд идущие реплики одной роли
    /// и гарантирует, что история начинается с реплики пользователя.
    static func prepare(_ messages: [AIMessage]) -> [RequestBody.Message] {
        var result: [RequestBody.Message] = []
        for message in messages {
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if result.isEmpty && message.role != .user { continue }
            let role = message.role.rawValue
            if let last = result.last, last.role == role {
                result[result.count - 1] = .init(role: role, content: last.content + "\n\n" + text)
            } else {
                result.append(.init(role: role, content: text))
            }
        }
        return result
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

    // MARK: - Вспомогательное

    private static func makeSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    private static func normalize(_ error: Error) -> Error {
        if error is AIServiceError || error is CancellationError { return error }
        if let error = error as? URLError {
            return error.code == .cancelled ? CancellationError() : AIServiceError(urlError: error)
        }
        if error is DecodingError { return AIServiceError.invalidResponse }
        return AIServiceError.network(error.localizedDescription)
    }
}

/// Разбор потока событий Anthropic Messages API.
enum AnthropicSSE {
    enum Event: Equatable {
        case text(String)
        case messageStop
        case ignored
    }

    /// Разбирает одну строку SSE. Ошибки и отказ модели приходят как `AIServiceError`.
    static func event(fromLine line: String) throws -> Event {
        guard line.hasPrefix("data:") else { return .ignored } // `event:`, комментарии, пустые строки
        let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty else { return .ignored }

        let event: StreamEvent
        do {
            event = try JSONDecoder().decode(StreamEvent.self, from: Data(payload.utf8))
        } catch {
            throw AIServiceError.invalidResponse
        }

        switch event.type {
        case "content_block_delta":
            if event.delta?.type == "text_delta", let text = event.delta?.text, !text.isEmpty {
                return .text(text)
            }
            return .ignored // thinking и прочие служебные блоки не показываем
        case "message_delta":
            if event.delta?.stopReason == "refusal" { throw AIServiceError.refused }
            return .ignored
        case "message_stop":
            return .messageStop
        case "error":
            throw apiError(type: event.error?.type, message: event.error?.message)
        default:
            return .ignored // message_start, content_block_start/stop, ping и новые типы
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

    private struct StreamEvent: Decodable {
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
