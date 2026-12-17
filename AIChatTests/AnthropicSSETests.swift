import Foundation
import Testing
@testable import AIChat

struct AnthropicSSETests {
    @Test func textDeltaIsReturned() throws {
        let line = #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Привет"}}"#
        #expect(try AnthropicSSE.event(fromLine: line) == .text("Привет"))
    }

    @Test func serviceLinesAreIgnored() throws {
        #expect(try AnthropicSSE.event(fromLine: "event: content_block_delta") == .ignored)
        #expect(try AnthropicSSE.event(fromLine: "") == .ignored)
        #expect(try AnthropicSSE.event(fromLine: #"data: {"type":"ping"}"#) == .ignored)
        #expect(try AnthropicSSE.event(fromLine: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":""}}"#) == .ignored)
    }

    @Test func messageStopEndsStream() throws {
        #expect(try AnthropicSSE.event(fromLine: #"data: {"type":"message_stop"}"#) == .messageStop)
    }

    @Test func streamErrorIsThrownWithReason() {
        let line = #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        #expect(throws: AIServiceError.overloaded) { try AnthropicSSE.event(fromLine: line) }
    }

    @Test func refusalIsAnError() {
        let line = #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"},"usage":{"output_tokens":1}}"#
        #expect(throws: AIServiceError.refused) { try AnthropicSSE.event(fromLine: line) }
    }

    @Test func httpErrorsCarryStatusAndMessage() {
        let body = Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"max_tokens is too large"}}"#.utf8)
        #expect(AnthropicSSE.httpError(status: 400, body: body) == .http(status: 400, message: "max_tokens is too large"))
        #expect(AnthropicSSE.httpError(status: 401, body: Data()) == .invalidAPIKey)
        #expect(AnthropicSSE.httpError(status: 429, body: Data()) == .rateLimited)
    }

    @Test func historyIsCleanedBeforeSending() {
        let prepared = AnthropicService.prepare([
            AIMessage(role: .assistant, text: "лишнее начало"),
            AIMessage(role: .user, text: "Вопрос 1"),
            AIMessage(role: .user, text: "Вопрос 2"),
            AIMessage(role: .assistant, text: ""),
            AIMessage(role: .assistant, text: "Ответ"),
        ])
        let expected = [
            AnthropicService.RequestBody.Message(role: "user", content: "Вопрос 1\n\nВопрос 2"),
            AnthropicService.RequestBody.Message(role: "assistant", content: "Ответ"),
        ]
        #expect(prepared == expected)
    }

    @Test func missingKeyIsReportedWithoutNetwork() async {
        let service = AnthropicService(configuration: .init(apiKey: "", model: "claude-opus-5-5"))
        await #expect(throws: AIServiceError.missingAPIKey) {
            for try await _ in service.streamReply(for: [AIMessage(role: .user, text: "Привет")]) {}
        }
    }
}
