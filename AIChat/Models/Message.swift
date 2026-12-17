import Foundation
import SwiftData

enum MessageRole: String, Codable, Sendable {
    case user
    case assistant
}

@Model
final class Message {
    var id: UUID
    var roleRawValue: String
    var text: String
    /// Порядковый номер внутри чата: надёжнее, чем сортировка по дате.
    var order: Int
    var createdAt: Date
    var chat: Chat?

    var role: MessageRole {
        get { MessageRole(rawValue: roleRawValue) ?? .assistant }
        set { roleRawValue = newValue.rawValue }
    }

    init(role: MessageRole, text: String, order: Int, createdAt: Date = .now) {
        self.id = UUID()
        self.roleRawValue = role.rawValue
        self.text = text
        self.order = order
        self.createdAt = createdAt
    }
}
