import Foundation

/// Событие потока ответа, общее для всех провайдеров.
enum StreamEvent: Equatable, Sendable {
    /// Очередной кусок текста ответа.
    case text(String)
    /// Сервер сообщил, что ответ закончен.
    case finished
}

/// Общая часть потоковых запросов: HTTP, чтение SSE по строкам, отмена и перевод ошибок.
/// Провайдер задаёт только сборку запроса, разбор строки и перевод HTTP-ошибок.
struct SSEStreamer: Sendable {
    let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    func stream(
        request: @escaping @Sendable () throws -> URLRequest,
        parseLine: @escaping @Sendable (String) throws -> [StreamEvent],
        httpError: @escaping @Sendable (Int, Data) -> AIServiceError
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(
                        request: try request(),
                        parseLine: parseLine,
                        httpError: httpError,
                        continuation: continuation
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.normalize(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(
        request: URLRequest,
        parseLine: (String) throws -> [StreamEvent],
        httpError: (Int, Data) -> AIServiceError,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIServiceError.invalidResponse }

        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count > 64_000 { break }
            }
            throw httpError(http.statusCode, body)
        }

        // AsyncLineSequence пропускает пустые строки-разделители SSE,
        // поэтому каждое событие разбирается по своей строке `data: …`.
        var finished = false
        lines: for try await line in bytes.lines {
            try Task.checkCancellation()
            for event in try parseLine(line) {
                switch event {
                case .text(let chunk):
                    continuation.yield(chunk)
                case .finished:
                    finished = true
                    break lines
                }
            }
        }
        try Task.checkCancellation()
        guard finished else {
            throw AIServiceError.stream(message: "соединение оборвалось до конца ответа")
        }
    }

    private static func normalize(_ error: Error) -> Error {
        if error is AIServiceError || error is CancellationError { return error }
        if let error = error as? URLError {
            return error.code == .cancelled ? CancellationError() : AIServiceError(urlError: error)
        }
        if error is DecodingError || error is EncodingError { return AIServiceError.invalidResponse }
        return AIServiceError.network(error.localizedDescription)
    }
}

/// Строка SSE вида `data: …` → полезная нагрузка; для остальных строк — nil.
func ssePayload(of line: String) -> String? {
    guard line.hasPrefix("data:") else { return nil } // `event:`, комментарии
    let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
    return payload.isEmpty ? nil : payload
}
