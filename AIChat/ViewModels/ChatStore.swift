import Foundation
import SwiftData

/// Создаёт и удаляет чаты и хранит их ViewModel, чтобы статус и идущая генерация
/// не терялись при переключении между чатами.
@MainActor
final class ChatStore {
    private let modelContext: ModelContext
    private let service: any AIService
    private var viewModels: [UUID: ChatViewModel] = [:]

    init(modelContext: ModelContext, service: any AIService) {
        self.modelContext = modelContext
        self.service = service
    }

    func viewModel(for chat: Chat) -> ChatViewModel {
        if let existing = viewModels[chat.id] { return existing }
        let viewModel = ChatViewModel(chat: chat, modelContext: modelContext, service: service)
        viewModels[chat.id] = viewModel
        return viewModel
    }

    func createChat() throws -> Chat {
        let chat = Chat()
        modelContext.insert(chat)
        try modelContext.save()
        return chat
    }

    func delete(_ chat: Chat) throws {
        viewModels[chat.id]?.stop()
        viewModels[chat.id] = nil
        modelContext.delete(chat)
        try modelContext.save()
    }
}
