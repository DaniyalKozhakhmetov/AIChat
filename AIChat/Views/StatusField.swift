import SwiftUI

/// Поле статуса: «Добро пожаловать», «Думаем», «Готово, ещё вопросы?» или причина ошибки.
struct StatusField: View {
    let status: ChatStatus

    var body: some View {
        HStack(spacing: 8) {
            if status == .thinking {
                ProgressView()
                    .controlSize(.small)
            } else if status.isError {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            Text(status.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .font(.footnote)
        .foregroundStyle(status.isError ? Color.red : Color.secondary)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .accessibilityElement(children: .combine)
    }
}
