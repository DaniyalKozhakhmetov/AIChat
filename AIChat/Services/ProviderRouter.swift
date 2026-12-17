import Foundation

/// `AIService`, который на каждый запрос берёт текущий выбор модели
/// и передаёт запрос сервису нужного провайдера.
/// Начатый поток остаётся у провайдера, выбранного в момент запроса.
struct ProviderRouter: AIService {
    let keys: APIKeys
    let session: URLSession
    let currentChoice: @Sendable () -> ModelChoice

    init(keys: APIKeys, session: URLSession, currentChoice: @escaping @Sendable () -> ModelChoice) {
        self.keys = keys
        self.session = session
        self.currentChoice = currentChoice
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        let choice = currentChoice()
        return service(for: choice.isSelectable ? choice : .default).streamReply(for: messages)
    }

    func service(for choice: ModelChoice) -> any AIService {
        switch choice.provider {
        case .gemini: GeminiService(apiKey: keys.gemini, model: choice.model, session: session)
        case .groq: GroqService(apiKey: keys.groq, model: choice.model, session: session)
        case .openRouter: OpenRouterService(apiKey: keys.openRouter, model: choice.model, session: session)
        case .anthropic: AnthropicService(apiKey: keys.anthropic, model: choice.model, session: session)
        }
    }

    /// Сессия для запросов к AI: таймаут ожидания очередной порции данных — 120 с.
    static func makeSession(timeout: TimeInterval = 120) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }
}
