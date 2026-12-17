import Foundation

/// Ошибки AI-сервиса с причиной, понятной человеку.
enum AIServiceError: Error, Equatable, Sendable {
    case missingAPIKey(provider: String, variable: String)
    case invalidAPIKey
    case noInternet
    case timeout
    case serverUnreachable
    case secureConnectionFailed
    case rateLimited
    case overloaded
    case refused
    case http(status: Int, message: String)
    case stream(message: String)
    case invalidResponse
    case network(String)

    /// Причина для поля статуса (без префикса «Ошибка:», его добавляет `ChatStatus`).
    var reason: String {
        switch self {
        case .missingAPIKey(let provider, let variable):
            "не задан ключ API \(provider) (впишите \(variable) в Secrets.xcconfig)"
        case .invalidAPIKey:
            "неверный ключ API"
        case .noInternet:
            "нет соединения с интернетом"
        case .timeout:
            "сервер не ответил вовремя (таймаут)"
        case .serverUnreachable:
            "сервер недоступен"
        case .secureConnectionFailed:
            "не удалось установить защищённое соединение"
        case .rateLimited:
            "слишком много запросов, попробуйте позже"
        case .overloaded:
            "сервер перегружен, попробуйте позже"
        case .refused:
            "модель отказалась отвечать на этот запрос"
        case .http(let status, let message):
            "сервер вернул код \(status): \(message)"
        case .stream(let message):
            "сбой во время генерации: \(message)"
        case .invalidResponse:
            "некорректный ответ сервера"
        case .network(let description):
            "сеть: \(description)"
        }
    }

    init(urlError: URLError) {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            self = .noInternet
        case .timedOut:
            self = .timeout
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            self = .serverUnreachable
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            self = .secureConnectionFailed
        default:
            self = .network(urlError.localizedDescription)
        }
    }

    /// Причина для любой ошибки, не только `AIServiceError`.
    static func reason(for error: Error) -> String {
        if let error = error as? AIServiceError { return error.reason }
        if let error = error as? URLError { return AIServiceError(urlError: error).reason }
        return error.localizedDescription
    }

    /// Отмена (кнопка «Стоп») — не ошибка.
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let error = error as? URLError, error.code == .cancelled { return true }
        return false
    }
}
