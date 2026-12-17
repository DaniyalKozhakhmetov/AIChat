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
