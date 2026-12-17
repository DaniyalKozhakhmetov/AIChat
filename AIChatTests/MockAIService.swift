import Foundation
@testable import AIChat

/// Мок `AIService`: на каждый запрос отдаёт заранее заданный сценарий.
final class MockAIService: AIService, @unchecked Sendable {
    enum Script: Sendable {
        /// Отдать части и закончить.
        case reply([String])
        /// Отдать части и упасть с ошибкой.
        case fail([String], AIServiceError)
        /// Отдать части и ждать, пока поток не отменят («Стоп»).
        case hang([String])
    }

    private let lock = NSLock()
    private var scripts: [Script]
    private var recordedRequests: [[AIMessage]] = []

    init(_ scripts: Script...) {
        self.scripts = scripts
    }

    var requests: [[AIMessage]] {
        lock.withLock { recordedRequests }
    }

    func streamReply(for messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        let script: Script = lock.withLock {
            recordedRequests.append(messages)
            return scripts.isEmpty ? .reply([]) : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                switch script {
                case .reply(let chunks):
                    for chunk in chunks { continuation.yield(chunk) }
                    continuation.finish()
                case .fail(let chunks, let error):
                    for chunk in chunks { continuation.yield(chunk) }
                    continuation.finish(throwing: error)
                case .hang(let chunks):
                    for chunk in chunks { continuation.yield(chunk) }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                    continuation.finish(throwing: CancellationError())
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
