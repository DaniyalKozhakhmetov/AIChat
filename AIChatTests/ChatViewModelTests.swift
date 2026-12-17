import Foundation
import SwiftData
import Testing
@testable import AIChat

@MainActor
struct ChatViewModelTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try ModelContainer(
            for: Chat.self, Message.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = container.mainContext
    }

    private func makeViewModel(_ service: MockAIService, chat: Chat = Chat()) -> ChatViewModel {
        context.insert(chat)
        return ChatViewModel(chat: chat, modelContext: context, service: service)
    }

    /// Ждёт условия, проверяя его между шагами планировщика.
    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now > deadline {
                Issue.record("Условие не выполнилось за \(timeout)")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - Статусы

    @Test func statusTextsMatchRequirements() {
        #expect(ChatStatus.idle.text == "Добро пожаловать")
        #expect(ChatStatus.thinking.text == "Думаем")
        #expect(ChatStatus.done.text == "Готово, ещё вопросы?")
        #expect(ChatStatus.error("нет соединения с интернетом").text == "Ошибка: нет соединения с интернетом")
    }

    @Test func newChatStartsIdle() {
        let viewModel = makeViewModel(MockAIService())
        #expect(viewModel.status == .idle)
        #expect(!viewModel.canRetry)
        #expect(!viewModel.canSend)
    }

    @Test func chatWithHistoryStartsDone() {
        let chat = Chat()
        context.insert(chat)
        chat.messages.append(Message(role: .user, text: "Привет", order: 0))
        chat.messages.append(Message(role: .assistant, text: "Здравствуйте", order: 1))
        let viewModel = ChatViewModel(chat: chat, modelContext: context, service: MockAIService())
        #expect(viewModel.status == .done)
    }

    // MARK: - Отправка и стриминг

    @Test func sendStreamsReplyAndFinishesDone() async {
        let service = MockAIService(.reply(["Сто", "лица ", "Франции — Париж."]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "  Столица Франции?  "

        viewModel.send()
        #expect(viewModel.status == .thinking)
        #expect(viewModel.isGenerating)
        #expect(viewModel.draft.isEmpty)
        #expect(!viewModel.canSend)

        await viewModel.waitForGeneration()

        #expect(viewModel.status == .done)
        #expect(viewModel.messages.map(\.role) == [.user, .assistant])
        #expect(viewModel.messages.map(\.text) == ["Столица Франции?", "Столица Франции — Париж."])
        #expect(viewModel.chat.title == "Столица Франции?")
        #expect(service.requests == [[AIMessage(role: .user, text: "Столица Франции?")]])
        #expect(!viewModel.canRetry)
    }

    @Test func textAppearsBeforeGenerationEnds() async throws {
        let service = MockAIService(.hang(["Первая часть"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Вопрос"
        viewModel.send()

        try await waitUntil { viewModel.messages.last?.text == "Первая часть" }
        #expect(viewModel.status == .thinking)

        viewModel.stop()
    }

    @Test func historyIsSentWithNextQuestion() async {
        let service = MockAIService(.reply(["Ответ 1"]), .reply(["Ответ 2"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Вопрос 1"
        viewModel.send()
        await viewModel.waitForGeneration()
        viewModel.draft = "Вопрос 2"
        viewModel.send()
        await viewModel.waitForGeneration()

        #expect(service.requests.last == [
            AIMessage(role: .user, text: "Вопрос 1"),
            AIMessage(role: .assistant, text: "Ответ 1"),
            AIMessage(role: .user, text: "Вопрос 2"),
        ])
        #expect(viewModel.chat.title == "Вопрос 1")
    }

    @Test func emptyDraftIsNotSent() {
        let service = MockAIService()
        let viewModel = makeViewModel(service)
        viewModel.draft = "   \n "
        viewModel.send()
        #expect(viewModel.messages.isEmpty)
        #expect(viewModel.status == .idle)
        #expect(service.requests.isEmpty)
    }

    @Test func cannotSendWhileGenerating() async throws {
        let service = MockAIService(.hang(["…"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Первый"
        viewModel.send()
        viewModel.draft = "Второй"
        #expect(!viewModel.canSend)
        #expect(!viewModel.canRetry)

        viewModel.send()
        #expect(service.requests.count == 1)
        #expect(viewModel.draft == "Второй")
        viewModel.stop()
    }

    // MARK: - Ошибки

    @Test func errorShowsReasonAndDropsEmptyReply() async {
        let viewModel = makeViewModel(MockAIService(.fail([], .noInternet)))
        viewModel.draft = "Вопрос"
        viewModel.send()
        await viewModel.waitForGeneration()

        #expect(viewModel.status == .error("нет соединения с интернетом"))
        #expect(viewModel.status.text == "Ошибка: нет соединения с интернетом")
        #expect(viewModel.messages.map(\.role) == [.user])
        #expect(viewModel.canRetry)
    }

    @Test func errorKeepsPartialText() async {
        let viewModel = makeViewModel(MockAIService(.fail(["Начало"], .http(status: 500, message: "Internal server error"))))
        viewModel.draft = "Вопрос"
        viewModel.send()
        await viewModel.waitForGeneration()

        #expect(viewModel.status == .error("сервер вернул код 500: Internal server error"))
        #expect(viewModel.messages.last?.text == "Начало")
    }

    @Test func emptyReplyIsAnError() async {
        let viewModel = makeViewModel(MockAIService(.reply([])))
        viewModel.draft = "Вопрос"
        viewModel.send()
        await viewModel.waitForGeneration()

        #expect(viewModel.status.isError)
        #expect(viewModel.messages.map(\.role) == [.user])
        #expect(viewModel.canRetry)
    }

    @Test func urlErrorsBecomeReadableReasons() {
        #expect(AIServiceError.reason(for: URLError(.notConnectedToInternet)) == "нет соединения с интернетом")
        #expect(AIServiceError.reason(for: URLError(.timedOut)) == "сервер не ответил вовремя (таймаут)")
        #expect(AIServiceError.reason(for: AIServiceError.invalidAPIKey) == "неверный ключ API")
        #expect(AIServiceError.isCancellation(CancellationError()))
        #expect(AIServiceError.isCancellation(URLError(.cancelled)))
        #expect(!AIServiceError.isCancellation(URLError(.timedOut)))
    }

    // MARK: - Стоп

    @Test func stopKeepsReceivedTextAndIsNotAnError() async throws {
        let viewModel = makeViewModel(MockAIService(.hang(["Частичный ответ"])))
        viewModel.draft = "Вопрос"
        viewModel.send()
        try await waitUntil { viewModel.messages.last?.text == "Частичный ответ" }

        viewModel.stop()

        #expect(viewModel.status == .done)
        #expect(!viewModel.isGenerating)
        #expect(viewModel.messages.map(\.text) == ["Вопрос", "Частичный ответ"])
        #expect(viewModel.canRetry)

        // Отменённая задача не должна переписать статус на ошибку.
        await viewModel.waitForGeneration()
        try await Task.sleep(for: .milliseconds(50))
        #expect(viewModel.status == .done)
    }

    @Test func stopBeforeFirstChunkRemovesEmptyReply() {
        let viewModel = makeViewModel(MockAIService(.hang([])))
        viewModel.draft = "Вопрос"
        viewModel.send()
        viewModel.stop()

        #expect(viewModel.status == .done)
        #expect(viewModel.messages.map(\.role) == [.user])
    }

    // MARK: - Повтор

    @Test func retryAfterErrorResendsLastQuestion() async {
        let service = MockAIService(.fail([], .timeout), .reply(["Готовый ответ"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Вопрос"
        viewModel.send()
        await viewModel.waitForGeneration()
        #expect(viewModel.status == .error("сервер не ответил вовремя (таймаут)"))

        viewModel.retry()
        #expect(viewModel.status == .thinking)
        #expect(!viewModel.canRetry)
        await viewModel.waitForGeneration()

        #expect(viewModel.status == .done)
        #expect(viewModel.messages.map(\.text) == ["Вопрос", "Готовый ответ"])
        #expect(service.requests.count == 2)
        #expect(service.requests[0] == service.requests[1])
        #expect(!viewModel.canRetry)
    }

    @Test func retryAfterStopReplacesInterruptedReply() async throws {
        let service = MockAIService(.hang(["Обрыв"]), .reply(["Полный ответ"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Вопрос"
        viewModel.send()
        try await waitUntil { viewModel.messages.last?.text == "Обрыв" }
        viewModel.stop()

        viewModel.retry()
        await viewModel.waitForGeneration()

        #expect(viewModel.status == .done)
        #expect(viewModel.messages.map(\.text) == ["Вопрос", "Полный ответ"])
        #expect(service.requests[1] == [AIMessage(role: .user, text: "Вопрос")])
    }

    @Test func retryIsUnavailableAfterSuccess() async {
        let service = MockAIService(.reply(["Ответ"]))
        let viewModel = makeViewModel(service)
        viewModel.draft = "Вопрос"
        viewModel.send()
        await viewModel.waitForGeneration()

        viewModel.retry()
        #expect(viewModel.status == .done)
        #expect(service.requests.count == 1)
    }
}
