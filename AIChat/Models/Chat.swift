import Foundation
import SwiftData

@Model
final class Chat {
    static let defaultTitle = "Новый чат"

    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Message.chat)
    var messages: [Message] = []

    init(title: String = Chat.defaultTitle, createdAt: Date = .now) {
        self.id = UUID()
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    /// Сообщения в порядке добавления.
    var sortedMessages: [Message] {
        messages.sorted { $0.order < $1.order }
    }

    var nextMessageOrder: Int {
        (messages.map(\.order).max() ?? -1) + 1
    }
}
