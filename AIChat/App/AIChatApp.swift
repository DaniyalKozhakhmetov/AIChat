import SwiftData
import SwiftUI

@main
struct AIChatApp: App {
    private let container: ModelContainer
    @State private var store: ChatStore
    @State private var selection: ModelSelection

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(for: Chat.self, Message.self)
        } catch {
            fatalError("Не удалось открыть хранилище истории чатов: \(error.localizedDescription)")
        }
        self.container = container
        _selection = State(initialValue: ModelSelection())
        // Роутер читает выбор при каждом запросе; ModelSelection пишет его в UserDefaults.
        let service = ProviderRouter(
            keys: .fromBuild(),
            session: ProviderRouter.makeSession(),
            currentChoice: { ModelSelection.load(from: .standard) }
        )
        _store = State(initialValue: ChatStore(modelContext: container.mainContext, service: service))
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .environment(selection)
        }
        .modelContainer(container)
    }
}
