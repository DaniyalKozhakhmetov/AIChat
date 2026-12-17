import Foundation

/// Провайдер AI и его модели, доступные в меню выбора.
enum AIProvider: String, Codable, CaseIterable, Sendable {
    case gemini
    case groq
    case openRouter
    case anthropic

    var displayName: String {
        switch self {
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .openRouter: "OpenRouter"
        case .anthropic: "Anthropic"
        }
    }

    var models: [String] {
        switch self {
        case .gemini: ["gemini-3.8-flash"]
        case .groq: ["groq/compound", "llama-3.1-8b-instant"]
        case .openRouter: [ // только бесплатные (`:free`)
            "google/gemma-4-26b-a4b-it:free",
            "z-ai/glm-5.3:free",
            "nvidia/nemotron-3.5-lightning:free",
            "nvidia/nemotron-3.5-super-vl:free",
        ]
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
    let openRouter: String
    let anthropic: String

    /// Ключи, обфусцированные при сборке из Secrets.xcconfig.
    static func fromBuild() -> APIKeys {
        APIKeys(
            gemini: ObfuscatedKey.gemini.reveal(),
            groq: ObfuscatedKey.groq.reveal(),
            openRouter: ObfuscatedKey.openRouter.reveal(),
            anthropic: ObfuscatedKey.anthropic.reveal()
        )
    }
}
