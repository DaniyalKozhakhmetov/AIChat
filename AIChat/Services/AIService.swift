import Foundation

/// Сообщение истории в том виде, в каком оно уходит в AI.
struct AIMessage: Equatable, Sendable {
    let role: MessageRole
    let text: String
}

/// Источник ответов AI. Реализацию можно заменить, не трогая ViewModel и экраны.
protocol AIService: Sendable {
    /// Возвращает ответ на последнее сообщение истории по частям, по мере генерации.
    /// Отмена задачи, которая читает поток, прерывает запрос.
    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error>
}

extension AIMessage {
    /// Убирает пустые сообщения, склеивает подряд идущие реплики одной роли
    /// и гарантирует, что история начинается с реплики пользователя.
    static func cleanedHistory(_ messages: [AIMessage]) -> [AIMessage] {
        var result: [AIMessage] = []
        for message in messages {
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if result.isEmpty && message.role != .user { continue }
            if let last = result.last, last.role == message.role {
                result[result.count - 1] = AIMessage(role: last.role, text: last.text + "\n\n" + text)
            } else {
                result.append(AIMessage(role: message.role, text: text))
            }
        }
        return result
    }
}
