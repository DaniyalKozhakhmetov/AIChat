import SwiftUI

struct MessageRow: View {
    let message: Message

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }

            Group {
                if message.text.isEmpty {
                    // Ответ ещё не начал приходить.
                    ProgressView()
                        .padding(.vertical, 4)
                } else {
                    Text(verbatim: message.text)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isUser ? Color.white : Color.primary)
            .background(
                isUser ? Color.accentColor : Color(uiColor: .secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )

            if !isUser { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isUser ? "Вы: \(message.text)" : "AI: \(message.text)")
    }
}
