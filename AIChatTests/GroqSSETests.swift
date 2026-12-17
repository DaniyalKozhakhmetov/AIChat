import Foundation
import Testing
@testable import AIChat

struct GroqSSETests {
    private func delta(_ delta: String, finish: String? = nil) -> String {
        let finishJSON = finish.map { #""\#($0)""# } ?? "null"
        return #"data: {"id":"chatcmpl-1","object":"chat.completion.chunk","choices":[{"index":0,"delta":\#(delta),"finish_reason":\#(finishJSON)}]}"#
    }

    @Test func textDelta() throws {
        #expect(try ChatCompletionsSSE.events(fromLine: delta(#"{"content":"Hi"}"#)) == [.text("Hi")])
    }

    @Test func doneFinishes() throws {
        #expect(try ChatCompletionsSSE.events(fromLine: "data: [DONE]") == [.finished])
    }

    @Test func roleOnlyDeltaIgnored() throws {
        #expect(try ChatCompletionsSSE.events(fromLine: delta(#"{"role":"assistant","content":""}"#)) == [])
        #expect(try ChatCompletionsSSE.events(fromLine: delta("{}", finish: "stop")) == [])
        #expect(try ChatCompletionsSSE.events(fromLine: "") == [])
    }

    @Test func contentFilterIsRefusal() {
        #expect(throws: AIServiceError.refused) {
            try ChatCompletionsSSE.events(fromLine: delta("{}", finish: "content_filter"))
        }
    }

    @Test func midStreamErrorHasReason() {
        let line = #"data: {"error":{"message":"Service unavailable","type":"internal_server_error"}}"#
        #expect(throws: AIServiceError.stream(message: "Service unavailable")) {
            try ChatCompletionsSSE.events(fromLine: line)
        }
    }

    @Test func httpErrors() {
        let invalidKey = Data(#"{"error":{"message":"Invalid API Key","type":"invalid_request_error","code":"invalid_api_key"}}"#.utf8)
        #expect(ChatCompletionsSSE.httpError(status: 401, body: invalidKey) == .invalidAPIKey)
        #expect(ChatCompletionsSSE.httpError(status: 429, body: Data()) == .rateLimited)
        #expect(ChatCompletionsSSE.httpError(status: 503, body: Data()) == .overloaded)
        let badModel = Data(#"{"error":{"message":"The model `x` does not exist","type":"invalid_request_error"}}"#.utf8)
        #expect(ChatCompletionsSSE.httpError(status: 404, body: badModel) == .http(status: 404, message: "The model `x` does not exist"))
    }

    @Test func requestShape() throws {
        let service = GroqService(apiKey: "k", model: "groq/compound", session: .shared)
        let request = try service.makeRequest(messages: [
            AIMessage(role: .user, text: "Q"),
            AIMessage(role: .assistant, text: "A"),
            AIMessage(role: .user, text: "Q2"),
        ])
        #expect(request.url?.absoluteString == "https://api.groq.com/openai/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")

        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["model"] as? String == "groq/compound")
        #expect(json["stream"] as? Bool == true)
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.compactMap { $0["role"] as? String } == ["user", "assistant", "user"])
        #expect(messages.last?["content"] as? String == "Q2")
    }

    @Test func missingKey() async {
        let service = GroqService(apiKey: "", model: "llama-3.1-8b-instant", session: .shared)
        await #expect(throws: AIServiceError.missingAPIKey(provider: "Groq", variable: "GROQ_API_KEY")) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Привет")]) {}
        }
    }

    @Test func streamsTextUntilDone() async throws {
        let path = "/stub-\(UUID().uuidString)/chat/completions"
        let body = [delta(#"{"content":"При"}"#), "", delta(#"{"content":"вет"}"#), "", "data: [DONE]", ""].joined(separator: "\n")
        var service = GroqService(apiKey: "k", model: "m", session: StubURLProtocol.session(path: path, body: body))
        service.endpoint = URL(string: "https://example.test\(path)")!
        var text = ""
        for try await piece in service.streamReply(for: [AIMessage(role: .user, text: "Q")]) { text += piece }
        #expect(text == "Привет")
    }

    @Test func streamWithoutDoneIsError() async {
        let path = "/stub-\(UUID().uuidString)/chat/completions"
        var service = GroqService(apiKey: "k", model: "m", session: StubURLProtocol.session(path: path, body: delta(#"{"content":"Обрыв"}"#) + "\n"))
        service.endpoint = URL(string: "https://example.test\(path)")!
        await #expect(throws: AIServiceError.stream(message: "соединение оборвалось до конца ответа")) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Q")]) {}
        }
    }
}
