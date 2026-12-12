import SwiftUI

struct CharacterListView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let episode: Episode
    private let screens: CharacterScreens
    @State private var lazyViewModel: LazyValue<CharacterListViewModel>
    @State private var characterLoad = CharacterLoad()

    /// Loading restarts whenever this changes.
    private struct CharacterLoad: Equatable {
        var visibleIDs: Set<Int> = []
        /// Changes on Retry, so loading restarts even though the same rows are visible.
        var retryCount = 0
    }

    init(
        episode: Episode,
        screens: CharacterScreens
    ) {
        self.episode = episode
        self.screens = screens
        _lazyViewModel = State(initialValue: LazyValue { screens.makeCharacterList(episode) })
    }

    private var viewModel: CharacterListViewModel { lazyViewModel.value }

    var body: some View {
        List {
            EpisodeSummaryView(episode: episode)
            charactersSection
        }
        .navigationTitle(.characterListTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: CharacterRoute.self) { route in
            CharacterDetailView {
                screens.makeCharacterDetail(route) { try await viewModel.character(id: route.id) }
            }
        }
        .task(id: characterLoad) { [characterLoad] in
            await viewModel.loadCharacters(visibleIDs: characterLoad.visibleIDs)
        }
        // The space is always reserved, so the list doesn't move when the bar comes and goes.
        .contentMargins(.bottom, FailedCharactersBar.reservedHeight, for: .scrollContent)
        .overlay(alignment: .bottom) { failedRowsOverlay }
    }

    private var failedRowsOverlay: some View {
        let hasFailedRows = viewModel.hasFailedRows(among: characterLoad.visibleIDs)
        return ZStack {
            if hasFailedRows {
                FailedCharactersBar { characterLoad.retryCount += 1 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: hasFailedRows)
    }

    private var charactersSection: some View {
        Section {
            ForEach(episode.characterIDs, id: \.self) { id in
                CharacterRow(
                    id: id,
                    character: viewModel.characters[id],
                    isUnavailable: viewModel.unavailableIDs.contains(id),
                    portraits: viewModel.portraits
                )
                // Each change restarts the loading task.
                // The view model waits for scrolling to settle, then fetches only missing characters.
                .onAppear { characterLoad.visibleIDs.insert(id) }
                .onDisappear { characterLoad.visibleIDs.remove(id) }
            }
            if episode.characterIDs.isEmpty {
                ContentUnavailableView(.characterListEmpty, systemImage: "person.slash")
            }
        } header: {
            Text(.characterListCount(episode.characterIDs.count))
                .textCase(nil)
                .foregroundStyle(.primary.opacity(0.7))
        }
    }
}

#if DEBUG
#Preview("Characters") {
    NavigationStack {
        CharacterListView(episode: PreviewData.episode, screens: AppDependencies.makePreviewScreens())
    }
}

#Preview("Character row states") {
    let portraits = CharacterListPortraits()
    let portraitLoader = AppDependencies.makePreviewPortraitLoader()
    let screens = AppDependencies.makePreviewScreens()
    let characterList = screens.makeCharacterList(PreviewData.episode)
    NavigationStack {
        List {
            CharacterRow(
                id: 1,
                character: PreviewData.character,
                isUnavailable: false,
                portraits: portraits
            )
            CharacterRow(
                id: 2,
                character: nil,
                isUnavailable: false,
                portraits: portraits
            )
            CharacterRow(
                id: 3,
                character: nil,
                isUnavailable: true,
                portraits: portraits
            )
        }
        .navigationDestination(for: CharacterRoute.self) { route in
            CharacterDetailView {
                screens.makeCharacterDetail(route) { try await characterList.character(id: route.id) }
            }
        }
        .task { await portraits.load(for: [PreviewData.character], using: portraitLoader) }
    }
}
#endif
