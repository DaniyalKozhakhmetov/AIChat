import Foundation
import Observation

/// Выбор модели для всего приложения; сохраняется между запусками.
@MainActor
@Observable
final class ModelSelection {
    nonisolated static let defaultsKey = "selectedModel"

    @ObservationIgnored private let defaults: UserDefaults
    private var stored: ModelChoice

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.stored = Self.load(from: defaults)
    }

    /// Недоступный выбор (например, Anthropic) заменяется моделью по умолчанию.
    var choice: ModelChoice {
        get { stored }
        set {
            stored = newValue.isSelectable ? newValue : .default
            if let data = try? JSONEncoder().encode(stored) {
                defaults.set(data, forKey: Self.defaultsKey)
            }
        }
    }

    /// Сохранённый выбор; нет его, он повреждён или недоступен — модель по умолчанию.
    nonisolated static func load(from defaults: UserDefaults) -> ModelChoice {
        guard let data = defaults.data(forKey: defaultsKey),
              let choice = try? JSONDecoder().decode(ModelChoice.self, from: data),
              choice.isSelectable
        else { return .default }
        return choice
    }
}
