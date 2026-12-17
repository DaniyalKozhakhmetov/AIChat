import Foundation
import Testing
@testable import AIChat

/// Изменяемый выбор модели, который можно читать из любого потока.
private final class ChoiceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ModelChoice
    init(_ value: ModelChoice) { self.value = value }
    var choice: ModelChoice {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

@MainActor
struct ProviderRouterTests {
    private let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
    private let noKeys = APIKeys(gemini: "", groq: "", anthropic: "")

    private func missingKey(_ stream: AsyncThrowingStream<String, Error>) async -> AIServiceError? {
        do {
            for try await _ in stream {}
            return nil
        } catch {
            return error as? AIServiceError
        }
    }

    @Test func defaultIsGemini() {
        #expect(ModelChoice.default == ModelChoice(provider: .gemini, model: "gemini-3.8-flash"))
        #expect(ModelSelection.load(from: defaults) == .default)
        #expect(ModelSelection(defaults: defaults).choice == .default)
    }

    @Test func providerCatalog() {
        #expect(AIProvider.gemini.models == ["gemini-3.8-flash"])
        #expect(AIProvider.groq.models == ["openai/gpt-oss-120b", "openai/gpt-oss-20b"])
        #expect(AIProvider.anthropic.models == ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])
        #expect(AIProvider.gemini.isAvailable && AIProvider.groq.isAvailable)
        #expect(!AIProvider.anthropic.isAvailable)
        #expect(AIProvider.allCases.map(\.displayName) == ["Gemini", "Groq", "Anthropic"])
    }

    @Test func choicePersists() {
        let groq = ModelChoice(provider: .groq, model: "openai/gpt-oss-20b")
        let selection = ModelSelection(defaults: defaults)
        selection.choice = groq
        #expect(ModelSelection.load(from: defaults) == groq)
        #expect(ModelSelection(defaults: defaults).choice == groq)
    }

    @Test func anthropicFallsBackToDefault() {
        let selection = ModelSelection(defaults: defaults)
        selection.choice = ModelChoice(provider: .anthropic, model: "claude-opus-5-5")
        #expect(selection.choice == .default)
        #expect(ModelSelection.load(from: defaults) == .default)
    }

    @Test func unknownModelFallsBack() {
        defaults.set(Data(#"{"provider":"groq","model":"llama-old"}"#.utf8), forKey: ModelSelection.defaultsKey)
        #expect(ModelSelection.load(from: defaults) == .default)
        defaults.set(Data("мусор".utf8), forKey: ModelSelection.defaultsKey)
        #expect(ModelSelection.load(from: defaults) == .default)
    }

    @Test func routerPicksServiceType() {
        let router = ProviderRouter(keys: noKeys, session: .shared, currentChoice: { .default })
        #expect(router.service(for: ModelChoice(provider: .gemini, model: "gemini-3.8-flash")) is GeminiService)
        #expect(router.service(for: ModelChoice(provider: .groq, model: "openai/gpt-oss-20b")) is GroqService)
        #expect(router.service(for: ModelChoice(provider: .anthropic, model: "claude-opus-5-5")) is AnthropicService)
        let groq = router.service(for: ModelChoice(provider: .groq, model: "openai/gpt-oss-20b")) as? GroqService
        #expect(groq?.model == "openai/gpt-oss-20b")
    }

    @Test func choiceReadPerRequest() async {
        let box = ChoiceBox(ModelChoice(provider: .groq, model: "openai/gpt-oss-20b"))
        let router = ProviderRouter(keys: noKeys, session: .shared, currentChoice: { box.choice })

        #expect(await missingKey(router.streamReply(for: [AIMessage(role: .user, text: "Q")]))
            == .missingAPIKey(provider: "Groq", variable: "GROQ_API_KEY"))
        box.choice = .default
        #expect(await missingKey(router.streamReply(for: [AIMessage(role: .user, text: "Q")]))
            == .missingAPIKey(provider: "Gemini", variable: "GEMINI_API_KEY"))
    }

    @Test func switchDuringGenerationKeepsStartedProvider() async {
        let box = ChoiceBox(ModelChoice(provider: .groq, model: "openai/gpt-oss-20b"))
        let router = ProviderRouter(keys: noKeys, session: .shared, currentChoice: { box.choice })
        let stream = router.streamReply(for: [AIMessage(role: .user, text: "Q")])
        box.choice = .default
        #expect(await missingKey(stream) == .missingAPIKey(provider: "Groq", variable: "GROQ_API_KEY"))
    }

    @Test func unavailableChoiceIsNotRouted() async {
        let router = ProviderRouter(
            keys: APIKeys(gemini: "", groq: "", anthropic: "would-be-used"),
            session: .shared,
            currentChoice: { ModelChoice(provider: .anthropic, model: "claude-opus-5-5") }
        )
        #expect(await missingKey(router.streamReply(for: [AIMessage(role: .user, text: "Q")]))
            == .missingAPIKey(provider: "Gemini", variable: "GEMINI_API_KEY"))
    }

    @Test func pickerShortName() {
        #expect(ModelPicker.shortName("openai/gpt-oss-120b") == "gpt-oss-120b")
        #expect(ModelPicker.shortName("gemini-3.8-flash") == "gemini-3.8-flash")
    }
}
