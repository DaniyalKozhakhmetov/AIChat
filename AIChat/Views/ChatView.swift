import SwiftUI

struct ChatView: View {
    @Bindable var viewModel: ChatViewModel

    private let bottomAnchor = "bottom"

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(viewModel.messages) { message in
                            MessageRow(message: message)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(bottomAnchor)
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: viewModel.messages.last?.text) {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
                .onChange(of: viewModel.messages.count) {
                    withAnimation {
                        proxy.scrollTo(bottomAnchor, anchor: .bottom)
                    }
                }
            }

            StatusField(status: viewModel.status)

            InputBar(
                text: $viewModel.draft,
                isGenerating: viewModel.isGenerating,
                canSend: viewModel.canSend,
                canRetry: viewModel.canRetry,
                onSend: { viewModel.send() },
                onStop: { viewModel.stop() },
                onRetry: { viewModel.retry() }
            )
        }
        .navigationTitle(viewModel.chat.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ModelPicker(isDisabled: viewModel.isGenerating)
            }
        }
    }
}
