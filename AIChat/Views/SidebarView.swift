import SwiftUI

struct SidebarView: View {
    let chats: [Chat]
    @Binding var selection: UUID?
    let onCreate: @MainActor () -> Void
    let onDelete: @MainActor (Chat) -> Void

    @State private var chatToDelete: Chat?

    var body: some View {
        List(selection: $selection) {
            ForEach(chats) { chat in
                NavigationLink(value: chat.id) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title)
                            .lineLimit(1)
                        Text(chat.updatedAt, format: .dateTime.day().month().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Удалить", systemImage: "trash", role: .destructive) {
                        chatToDelete = chat
                    }
                }
                .contextMenu {
                    Button("Удалить", systemImage: "trash", role: .destructive) {
                        chatToDelete = chat
                    }
                }
            }
        }
        .overlay {
            if chats.isEmpty {
                ContentUnavailableView(
                    "Чатов пока нет",
                    systemImage: "bubble.left",
                    description: Text("Нажмите «+», чтобы начать.")
                )
            }
        }
        .navigationTitle("Чаты")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Новый чат", systemImage: "plus") { onCreate() }
            }
        }
        .confirmationDialog(
            "Удалить чат?",
            isPresented: Binding(
                get: { chatToDelete != nil },
                set: { if !$0 { chatToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: chatToDelete
        ) { chat in
            Button("Удалить «\(chat.title)»", role: .destructive) {
                onDelete(chat)
                chatToDelete = nil
            }
            Button("Отмена", role: .cancel) {
                chatToDelete = nil
            }
        } message: { _ in
            Text("История этого чата будет удалена без возможности восстановления.")
        }
    }
}
