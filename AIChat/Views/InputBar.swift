import SwiftUI

/// Поле ввода и кнопки «Повтор», «Отправить» / «Стоп».
struct InputBar: View {
    @Binding var text: String
    let isGenerating: Bool
    let canSend: Bool
    let canRetry: Bool
    let onSend: @MainActor () -> Void
    let onStop: @MainActor () -> Void
    let onRetry: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button("Повторить", systemImage: "arrow.clockwise") { onRetry() }
                .labelStyle(.iconOnly)
                .font(.title2)
                .disabled(!canRetry)

            TextField("Ваш вопрос", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)

            if isGenerating {
                Button("Стоп", systemImage: "stop.circle.fill") { onStop() }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .tint(.red)
            } else {
                Button("Отправить", systemImage: "arrow.up.circle.fill") { onSend() }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .disabled(!canSend)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
