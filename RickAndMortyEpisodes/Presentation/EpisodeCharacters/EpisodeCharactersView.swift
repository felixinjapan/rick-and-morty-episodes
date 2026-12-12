import SwiftUI

struct EpisodeCharactersView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let episode: Episode
    let screens: CharacterScreens
    @State private var lazyViewModel: LazyValue<EpisodeCharactersViewModel>
    @State private var visibleIDs: Set<Int> = []
    @State private var viewport: CGRect = .zero
    /// Part of the loading task's identity, so Retry reloads the same visible rows.
    @State private var retryCount = 0

    private struct CastLoad: Equatable {
        let visibleIDs: Set<Int>
        let retryCount: Int
    }

    init(
        episode: Episode,
        screens: CharacterScreens
    ) {
        self.episode = episode
        self.screens = screens
        _lazyViewModel = State(initialValue: LazyValue { screens.makeCast(episode) })
    }

    private var viewModel: EpisodeCharactersViewModel { lazyViewModel.value }

    var body: some View {
        List {
            episodeSummarySection
            castSection
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
        .navigationTitle(.episodeCharactersTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: CharacterRoute.self) { route in
            CharacterDetailView {
                screens.makeDetail(route) { try await viewModel.character(id: route.id) }
            }
        }
        .task(id: CastLoad(visibleIDs: visibleIDs, retryCount: retryCount)) { [visibleIDs] in
            await viewModel.loadVisibleCast(visibleIDs: visibleIDs)
        }
        // An overlay, not a safe-area inset: an inset shrinks the viewport, so a failed row at the
        // bottom edge flips between visible (bar shown) and hidden (bar gone) forever.
        .contentMargins(.bottom, FailedCastRowsBar.reservedHeight, for: .scrollContent)
        .overlay(alignment: .bottom) {
            if viewModel.hasFailedRows(among: visibleIDs) {
                FailedCastRowsBar { retryCount += 1 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: viewModel.hasFailedRows(among: visibleIDs))
    }

    private var episodeSummarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(episode.code)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(episode.spokenCode)
                Text(episode.name)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Label {
                    Text(episode.airedDateLabel)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "calendar")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .padding(10)
                .background(.tint.opacity(0.10), in: .rect(cornerRadius: 12))
            }
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
    }

    private var castSection: some View {
        Section {
            ForEach(episode.characterIDs, id: \.self) { id in
                EpisodeCharacterRow(
                    id: id,
                    character: viewModel.characters[id],
                    isUnavailable: viewModel.unavailableIDs.contains(id),
                    portraits: viewModel.portraits,
                    viewport: viewport
                ) { isVisible in
                    updateVisibility(for: id, isVisible: isVisible)
                }
            }
            if episode.characterIDs.isEmpty {
                ContentUnavailableView(.episodeCharactersEmpty, systemImage: "person.slash")
            }
        } header: {
            Text(.episodeCharactersCount(episode.characterIDs.count))
                .textCase(nil)
                .foregroundStyle(.primary.opacity(0.7))
        }
    }

    private func updateVisibility(
        for id: Int,
        isVisible: Bool
    ) {
        if isVisible {
            visibleIDs.insert(id)
        } else {
            visibleIDs.remove(id)
        }
    }
}

#if DEBUG
#Preview("Characters") {
    NavigationStack {
        EpisodeCharactersView(episode: PreviewData.episode, screens: AppDependencies.makePreviewScreens())
    }
}

#Preview("Character row states") {
    let portraits = EpisodeCharacterPortraits()
    let portraitLoader = AppDependencies.makePreviewPortraitLoader()
    let screens = AppDependencies.makePreviewScreens()
    let cast = screens.makeCast(PreviewData.episode)
    NavigationStack {
        List {
            EpisodeCharacterRow(
                id: 1,
                character: PreviewData.character,
                isUnavailable: false,
                portraits: portraits,
                viewport: .zero
            ) { _ in }
            EpisodeCharacterRow(
                id: 2,
                character: nil,
                isUnavailable: false,
                portraits: portraits,
                viewport: .zero
            ) { _ in }
            EpisodeCharacterRow(
                id: 3,
                character: nil,
                isUnavailable: true,
                portraits: portraits,
                viewport: .zero
            ) { _ in }
        }
        .navigationDestination(for: CharacterRoute.self) { route in
            CharacterDetailView {
                screens.makeDetail(route) { try await cast.character(id: route.id) }
            }
        }
        .task { await portraits.load(for: [PreviewData.character], using: portraitLoader) }
    }
}
#endif
