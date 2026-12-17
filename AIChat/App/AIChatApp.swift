import SwiftData
import SwiftUI

@main
struct AIChatApp: App {
    private let container: ModelContainer
    @State private var store: ChatStore

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(for: Chat.self, Message.self)
        } catch {
            fatalError("Не удалось открыть хранилище истории чатов: \(error.localizedDescription)")
        }
        self.container = container
        let service = AnthropicService(configuration: .fromBundle())
        _store = State(initialValue: ChatStore(modelContext: container.mainContext, service: service))
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
        }
        .modelContainer(container)
    }
}
