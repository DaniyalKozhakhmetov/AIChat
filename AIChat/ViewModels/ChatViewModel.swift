import Foundation
import Observation
import SwiftData

/// Логика одного чата: отправка, потоковый ответ, остановка, повтор и статус.
@MainActor
@Observable
final class ChatViewModel {
    let chat: Chat
    var draft = ""
    private(set) var status: ChatStatus
    /// Повтор доступен после ошибки или остановки.
    private var retryAvailable = false

    @ObservationIgnored private let service: any AIService
    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var generationID: UUID?
    @ObservationIgnored private var streamingMessage: Message?

    init(chat: Chat, modelContext: ModelContext, service: any AIService) {
        self.chat = chat
        self.modelContext = modelContext
        self.service = service
        self.status = chat.messages.isEmpty ? .idle : .done
    }

    var messages: [Message] { chat.sortedMessages }

    var isGenerating: Bool { status == .thinking }

    var canSend: Bool {
        !isGenerating && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canRetry: Bool {
        retryAvailable && !isGenerating && chat.messages.contains { $0.role == .user }
    }

    // MARK: - Действия

    func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isGenerating else { return }
        draft = ""
        if chat.messages.isEmpty {
            chat.title = Self.title(from: question)
        }
        append(role: .user, text: question)
        startGeneration()
    }

    /// Прерывает генерацию. Уже полученный текст остаётся, статус — «готово».
    func stop() {
        guard isGenerating else { return }
        let task = generationTask
        generationID = nil
        generationTask = nil
        task?.cancel()
        removeIfEmpty(streamingMessage)
        streamingMessage = nil
        status = .done
        retryAvailable = true
        save()
    }

    /// Повторно отправляет последний вопрос, заменяя неудачный или прерванный ответ.
    func retry() {
        guard canRetry else { return }
        let sorted = chat.sortedMessages
        guard let lastQuestion = sorted.lastIndex(where: { $0.role == .user }) else { return }
        for message in sorted[(lastQuestion + 1)...] {
            remove(message)
        }
        startGeneration()
    }

    /// Ждёт окончания текущей генерации (нужно тестам).
    func waitForGeneration() async {
        await generationTask?.value
    }

    // MARK: - Генерация

    private func startGeneration() {
        let history = chat.sortedMessages.map { AIMessage(role: $0.role, text: $0.text) }
        let reply = append(role: .assistant, text: "")
        streamingMessage = reply
        retryAvailable = false
        guard save() else {
            remove(reply)
            streamingMessage = nil
            retryAvailable = true
            return
        }

        let id = UUID()
        generationID = id
        status = .thinking
        let stream = service.streamReply(for: history)
        generationTask = Task { [weak self] in
            await self?.consume(stream, id: id)
        }
    }

    private func consume(_ stream: AsyncThrowingStream<String, Error>, id: UUID) async {
        do {
            for try await chunk in stream {
                guard generationID == id else { return }
                streamingMessage?.text += chunk
            }
            finish(id: id, error: nil)
        } catch {
            finish(id: id, error: error)
        }
    }

    private func finish(id: UUID, error: Error?) {
        // Генерация уже завершена кнопкой «Стоп» или заменена новой.
        guard generationID == id else { return }
        generationID = nil
        generationTask = nil
        let reply = streamingMessage
        streamingMessage = nil

        if let error, !AIServiceError.isCancellation(error) {
            removeIfEmpty(reply)
            status = .error(AIServiceError.reason(for: error))
            retryAvailable = true
        } else if error != nil {
            removeIfEmpty(reply)
            status = .done
            retryAvailable = true
        } else if let reply, reply.text.isEmpty {
            remove(reply)
            status = .error(AIServiceError.stream(message: "получен пустой ответ").reason)
            retryAvailable = true
        } else {
            status = .done
            retryAvailable = false
        }
        save()
    }

    // MARK: - Хранение

    @discardableResult
    private func append(role: MessageRole, text: String) -> Message {
        let message = Message(role: role, text: text, order: chat.nextMessageOrder)
        chat.messages.append(message)
        chat.updatedAt = .now
        return message
    }

    private func removeIfEmpty(_ message: Message?) {
        guard let message, message.text.isEmpty else { return }
        remove(message)
    }

    private func remove(_ message: Message) {
        chat.messages.removeAll { $0.id == message.id }
        modelContext.delete(message)
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            status = .error("не удалось сохранить историю: \(error.localizedDescription)")
            return false
        }
    }

    static func title(from question: String) -> String {
        let line = question
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let limit = 40
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }
}
