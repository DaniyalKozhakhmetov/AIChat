import SwiftUI

/// Меню выбора провайдера и модели в шапке чата. Выбор общий для всего приложения.
struct ModelPicker: View {
    @Environment(ModelSelection.self) private var selection
    let isDisabled: Bool

    var body: some View {
        Menu {
            ForEach(AIProvider.allCases, id: \.self) { provider in
                Section(provider.isAvailable ? provider.displayName : "\(provider.displayName) — в работе") {
                    ForEach(provider.models, id: \.self) { model in
                        modelButton(ModelChoice(provider: provider, model: model))
                    }
                }
            }
        } label: {
            // В тулбаре Label показывает только иконку, поэтому текст и иконка — отдельно.
            HStack(spacing: 4) {
                Image(systemName: "cpu")
                Text(Self.shortName(selection.choice.model))
                    .font(.subheadline)
                    .lineLimit(1)
            }
        }
        .disabled(isDisabled)
        .accessibilityLabel("Модель: \(selection.choice.provider.displayName), \(selection.choice.model)")
    }

    private func modelButton(_ choice: ModelChoice) -> some View {
        Button {
            selection.choice = choice
        } label: {
            if selection.choice == choice {
                Label(choice.model, systemImage: "checkmark")
            } else {
                Text(choice.model)
            }
        }
        .disabled(!choice.provider.isAvailable)
    }

    /// «openai/gpt-oss-120b» → «gpt-oss-120b», чтобы ярлык помещался в шапку.
    static func shortName(_ model: String) -> String {
        model.split(separator: "/").last.map(String.init) ?? model
    }
}
