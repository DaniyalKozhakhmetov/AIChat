import Foundation

/// Состояние чата, которое показывается в поле статуса.
/// Тексты заданы требованиями (CLAUDE.md) и меняются только вместе с ними.
enum ChatStatus: Equatable, Sendable {
    case idle
    case thinking
    case done
    case error(String)

    var text: String {
        switch self {
        case .idle: "Добро пожаловать"
        case .thinking: "Думаем"
        case .done: "Готово, ещё вопросы?"
        case .error(let reason): "Ошибка: \(reason)"
        }
    }

    var isError: Bool {
        if case .error = self { return true }
        return false
    }
}
