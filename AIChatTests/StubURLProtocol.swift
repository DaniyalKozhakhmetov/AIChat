import Foundation

/// Подменяет ответы сервера в тестах. Ответ выбирается по пути URL, поэтому
/// параллельные тесты не мешают друг другу, если используют разные пути (модели).
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private struct Stub {
        let status: Int
        let body: Data
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stubs: [String: Stub] = [:]

    /// Сессия, которая на запрос с путём `path` отвечает `status` и `body`.
    static func session(path: String, status: Int = 200, body: String) -> URLSession {
        lock.withLock { stubs[path] = Stub(status: status, body: Data(body.utf8)) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let stub = Self.lock.withLock({ Self.stubs[url.path] }),
              let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
