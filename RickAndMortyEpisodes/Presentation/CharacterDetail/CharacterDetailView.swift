import SwiftUI

struct CharacterDetailView: View {
    @State private var lazyViewModel: LazyValue<CharacterDetailViewModel>

    /// Called at most once per presentation, however often the destination is re-evaluated.
    init(makeViewModel: @escaping () -> CharacterDetailViewModel) {
        _lazyViewModel = State(initialValue: LazyValue(makeViewModel))
    }

    private var viewModel: CharacterDetailViewModel { lazyViewModel.value }

    var body: some View {
        content
            .navigationTitle(viewModel.character?.name ?? String(localized: .characterDetailTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    exportButton
                }
            }
            .task { await viewModel.load() }
    }

    private var exportButton: some View {
        let label = Label(.characterDetailExport, systemImage: "square.and.arrow.up")
            .labelStyle(.iconOnly)
        // Both branches share one identifier, so UI tests find the button before the file exists.
        return Group {
            if let file = viewModel.exportFile {
                ShareLink(item: file, preview: SharePreview(file.title)) { label }
            } else {
                Button {} label: { label }
                    .disabled(true)
            }
        }
        .accessibilityIdentifier("characterDetail.export")
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            CharacterDetailContent(id: viewModel.characterID, character: nil, portraitPhase: .loading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(.characterDetailLoading)
                .accessibilityValue(Text(.characterTitle(viewModel.characterID)))
                .accessibilityIdentifier("characterDetail.loading")
        case .failed(let message):
            ContentUnavailableView {
                Label(.characterDetailLoadErrorTitle, systemImage: "exclamationmark.triangle")
                    .accessibilityIdentifier("characterDetail.loadError")
            } description: {
                Text(message)
            } actions: {
                Button(.commonRetry) { Task { await viewModel.load() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("characterDetail.retry")
            }
        case .loaded(let character):
            CharacterDetailContent(
                id: viewModel.characterID, character: character, portraitPhase: viewModel.portraitPhase
            )
                .task { await viewModel.loadPortrait() }
        }
    }
}

#if DEBUG
#Preview("Loaded") {
    characterDetailPreview()
}

#Preview("Offline") {
    characterDetailPreview(networkUnavailable: true)
}

#Preview("Character content") {
    CharacterDetailContent(
        id: PreviewData.character.id,
        character: PreviewData.character,
        portraitPhase: UIImage(data: RecordedResponses.portrait)?.cgImage.map(CharacterPortraitPhase.loaded) ?? .failed
    )
}

@MainActor
private func characterDetailPreview(networkUnavailable: Bool = false) -> some View {
    let screens = AppDependencies.makePreviewScreens(networkUnavailable: networkUnavailable)
    let characterList = screens.makeCharacterList(PreviewData.episode)
    return NavigationStack {
        CharacterDetailView {
            screens.makeCharacterDetail(CharacterRoute(id: 1, character: nil)) {
                try await characterList.character(id: 1)
            }
        }
    }
}
#endif
