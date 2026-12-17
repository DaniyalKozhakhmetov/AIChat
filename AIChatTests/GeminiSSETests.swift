import Foundation
import Testing
@testable import AIChat

struct GeminiSSETests {
    private func chunk(_ parts: String, finish: String? = nil) -> String {
        let finishJSON = finish.map { #","finishReason":"\#($0)""# } ?? ""
        return #"data: {"candidates":[{"content":{"parts":[\#(parts)],"role":"model"}\#(finishJSON)}]}"#
    }

    @Test func textChunk() throws {
        #expect(try GeminiSSE.events(fromLine: chunk(#"{"text":"Привет"}"#)) == [.text("Привет")])
    }

    @Test func lastChunkGivesTextThenFinished() throws {
        #expect(try GeminiSSE.events(fromLine: chunk(#"{"text":"!"}"#, finish: "STOP")) == [.text("!"), .finished])
        #expect(try GeminiSSE.events(fromLine: chunk(#"{"text":"…"}"#, finish: "MAX_TOKENS")) == [.text("…"), .finished])
    }

    @Test func thoughtPartsAreSkipped() throws {
        let line = chunk(#"{"text":"думаю","thought":true},{"text":"Ответ"}"#)
        #expect(try GeminiSSE.events(fromLine: line) == [.text("Ответ")])
    }

    @Test func serviceLinesAreIgnored() throws {
        #expect(try GeminiSSE.events(fromLine: "") == [])
        #expect(try GeminiSSE.events(fromLine: ": keep-alive") == [])
    }

    @Test func safetyFinishIsRefusal() {
        #expect(throws: AIServiceError.refused) {
            try GeminiSSE.events(fromLine: chunk(#"{"text":""}"#, finish: "SAFETY"))
        }
    }

    @Test func blockedPromptIsRefusal() {
        let line = #"data: {"promptFeedback":{"blockReason":"SAFETY"}}"#
        #expect(throws: AIServiceError.refused) { try GeminiSSE.events(fromLine: line) }
    }

    @Test func httpErrors() {
        let invalidKey = Data(#"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT","details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"API_KEY_INVALID"}]}}"#.utf8)
        #expect(GeminiSSE.httpError(status: 400, body: invalidKey) == .invalidAPIKey)
        #expect(GeminiSSE.httpError(status: 401, body: Data()) == .invalidAPIKey)
        #expect(GeminiSSE.httpError(status: 429, body: Data()) == .rateLimited)
        #expect(GeminiSSE.httpError(status: 503, body: Data()) == .overloaded)
        let badModel = Data(#"{"error":{"code":400,"message":"Bad model","status":"INVALID_ARGUMENT"}}"#.utf8)
        #expect(GeminiSSE.httpError(status: 400, body: badModel) == .http(status: 400, message: "Bad model"))
    }

    @Test func requestShape() throws {
        let service = GeminiService(apiKey: "k", model: "gemini-3.8-flash", session: .shared)
        let request = try service.makeRequest(messages: [
            AIMessage(role: .user, text: "Q"),
            AIMessage(role: .assistant, text: "A"),
            AIMessage(role: .user, text: "Q2"),
        ])
        #expect(request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:streamGenerateContent?alt=sse")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "k")

        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let contents = try #require(json["contents"] as? [[String: Any]])
        #expect(contents.compactMap { $0["role"] as? String } == ["user", "model", "user"])
        let firstParts = try #require(contents.first?["parts"] as? [[String: Any]])
        #expect(firstParts.first?["text"] as? String == "Q")
    }

    @Test func missingKey() async {
        let service = GeminiService(apiKey: "", model: "gemini-3.8-flash", session: .shared)
        await #expect(throws: AIServiceError.missingAPIKey(provider: "Gemini", variable: "GEMINI_API_KEY")) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Привет")]) {}
        }
    }

    @Test func streamsTextUntilFinish() async throws {
        let model = "stub-\(UUID().uuidString)"
        let body = [chunk(#"{"text":"При"}"#), "", chunk(#"{"text":"вет"}"#, finish: "STOP"), ""].joined(separator: "\n")
        let session = StubURLProtocol.session(path: "/v1beta/models/\(model):streamGenerateContent", body: body)
        let service = GeminiService(apiKey: "k", model: model, session: session)
        var text = ""
        for try await piece in service.streamReply(for: [AIMessage(role: .user, text: "Q")]) { text += piece }
        #expect(text == "Привет")
    }

    @Test func streamWithoutFinishIsError() async {
        let model = "stub-\(UUID().uuidString)"
        let session = StubURLProtocol.session(path: "/v1beta/models/\(model):streamGenerateContent", body: chunk(#"{"text":"Обрыв"}"#) + "\n")
        let service = GeminiService(apiKey: "k", model: model, session: session)
        await #expect(throws: AIServiceError.stream(message: "соединение оборвалось до конца ответа")) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Q")]) {}
        }
    }

    @Test(.timeLimit(.minutes(1))) func httpErrorEndsStreamWithReason() async {
        let model = "stub-\(UUID().uuidString)"
        let body = #"{"error":{"code":503,"message":"This model is currently experiencing high demand.","status":"UNAVAILABLE"}}"#
        let session = StubURLProtocol.session(path: "/v1beta/models/\(model):streamGenerateContent", status: 503, body: body)
        let service = GeminiService(apiKey: "k", model: model, session: session)
        await #expect(throws: AIServiceError.overloaded) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Q")]) {}
        }
    }

    @Test func permissionDeniedKeepsGoogleReason() {
        let body = Data(#"{"error":{"code":403,"message":"Generative Language API has not been used in project 123 before or it is disabled.","status":"PERMISSION_DENIED"}}"#.utf8)
        #expect(GeminiSSE.httpError(status: 403, body: body)
            == .http(status: 403, message: "Generative Language API has not been used in project 123 before or it is disabled."))
    }

    @Test func appDefaults() {
        #expect(GeminiService.defaultModel == "gemini-3.8-flash")
        #expect(GeminiService.makeSession().configuration.timeoutIntervalForRequest == 120)
    }
}
