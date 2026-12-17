import Foundation

/// Провайдер AI и его модели, доступные в меню выбора.
enum AIProvider: String, Codable, CaseIterable, Sendable {
    case gemini
    case groq
    case anthropic

    var displayName: String {
        switch self {
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .anthropic: "Anthropic"
        }
    }

    var models: [String] {
        switch self {
        case .gemini: ["gemini-3.8-flash"]
        case .groq: ["openai/gpt-oss-120b", "openai/gpt-oss-20b"]
        case .anthropic: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
        }
    }

    /// Anthropic пока «в работе»: виден в меню, но выбрать его нельзя.
    var isAvailable: Bool { self != .anthropic }
}

/// Выбранные провайдер и модель.
struct ModelChoice: Codable, Equatable, Sendable {
    let provider: AIProvider
    let model: String

    static let `default` = ModelChoice(provider: .gemini, model: "gemini-3.8-flash")

    /// Выбор допустим: провайдер доступен и модель есть в его списке.
    var isSelectable: Bool {
        provider.isAvailable && provider.models.contains(model)
    }
}

/// Ключи API всех провайдеров.
struct APIKeys: Sendable {
    let gemini: String
    let groq: String
    let anthropic: String

    /// Ключи, обфусцированные при сборке из Secrets.xcconfig.
    static func fromBuild() -> APIKeys {
        APIKeys(
            gemini: ObfuscatedKey.gemini.reveal(),
            groq: ObfuscatedKey.groq.reveal(),
            anthropic: ObfuscatedKey.anthropic.reveal()
        )
    }
}
