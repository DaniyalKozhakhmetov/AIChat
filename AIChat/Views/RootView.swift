import SwiftData
import SwiftUI

/// Сайдбар со списком чатов и экран выбранного чата.
struct RootView: View {
    let store: ChatStore

    @Query(sort: \Chat.updatedAt, order: .reverse) private var chats: [Chat]
    @State private var selectedChatID: UUID?
    @State private var storageError: String?

    var body: some View {
        NavigationSplitView {
            SidebarView(
                chats: chats,
                selection: $selectedChatID,
                onCreate: createChat,
                onDelete: deleteChat
            )
        } detail: {
            if let chat = chats.first(where: { $0.id == selectedChatID }) {
                ChatView(viewModel: store.viewModel(for: chat))
                    .id(chat.id)
            } else {
                ContentUnavailableView(
                    "Выберите чат",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Или создайте новый кнопкой «+».")
                )
            }
        }
        .alert(
            "Не удалось изменить историю",
            isPresented: Binding(
                get: { storageError != nil },
                set: { if !$0 { storageError = nil } }
            ),
            presenting: storageError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { reason in
            Text(reason)
        }
    }

    private func createChat() {
        do {
            let chat = try store.createChat()
            selectedChatID = chat.id
        } catch {
            storageError = error.localizedDescription
        }
    }

    private func deleteChat(_ chat: Chat) {
        if selectedChatID == chat.id {
            selectedChatID = nil
        }
        do {
            try store.delete(chat)
        } catch {
            storageError = error.localizedDescription
        }
    }
}
