import SwiftUI

struct CharacterRoute: Hashable {
    let id: Int
    let character: CharacterDetails?
}

struct EpisodeCharactersView: View {
    let episode: Episode
    let screens: CharacterScreens
    @State private var lazyViewModel: LazyValue<EpisodeCharactersViewModel>
    @State private var visibleIDs: Set<Int> = []
    @State private var viewport: CGRect = .zero

    init(episode: Episode, screens: CharacterScreens) {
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
        .task(id: visibleIDs) { [visibleIDs] in
            await viewModel.loadVisibleCast(visibleIDs: visibleIDs)
        }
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

    private func updateVisibility(for id: Int, isVisible: Bool) {
        if isVisible {
            visibleIDs.insert(id)
        } else {
            visibleIDs.remove(id)
        }
    }
}

private struct EpisodeCharacterRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: Int
    let character: CharacterDetails?
    let isUnavailable: Bool
    let portraits: EpisodeCharacterPortraits
    let viewport: CGRect
    let visibilityChanged: (Bool) -> Void
    @ScaledMetric(relativeTo: .body) private var portraitSize = 52
    /// Kept so `.onAppear` can report it again when a row comes back: the geometry action only runs
    /// when the answer changes.
    @State private var isVisible = false

    private enum Status {
        case loaded(CharacterDetails)
        case unavailable
        case loading
    }

    /// The view model never keeps a loaded character marked unavailable; if it did, the details win.
    private var status: Status {
        if let character { .loaded(character) } else if isUnavailable { .unavailable } else { .loading }
    }

    private var isLoading: Bool {
        if case .loading = status { true } else { false }
    }

    var body: some View {
        // The transform captures a copy so it doesn't capture the view itself.
        let viewport = viewport
        let visibility = CastRowVisibility()
        // Tappable while loading: the ID is already known, and the detail screen resolves it itself.
        NavigationLink(value: CharacterRoute(id: id, character: character)) {
            label
        }
        .accessibilityIdentifier(isLoading ? "episodeCharacters.loading.\(id)" : "character.link.\(id)")
        .accessibilityValue(isLoading ? Text(.characterDetailLoading) : Text(verbatim: ""))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: character != nil)
        // Called only when visible/not-visible changes, so scrolling doesn't re-render every row on every frame.
        .onGeometryChange(for: Bool.self) { proxy in
            visibility.isVisible(proxy.frame(in: .global), viewport: viewport)
        } action: { visible in
            isVisible = visible
            visibilityChanged(visible)
        }
        .onAppear { visibilityChanged(isVisible) }
        .onDisappear { visibilityChanged(false) }
    }

    private var label: some View {
        let size = min(portraitSize, 80)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return layout {
            Group {
                switch status {
                case .loaded(let character):
                    CharacterPortraitContent(
                        name: character.name, size: size, phase: portraits.phase(for: character.imageURL)
                    )
                case .unavailable:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.2)
                        .foregroundStyle(.orange)
                case .loading:
                    Image(systemName: "person.crop.square.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                switch status {
                case .loaded(let character):
                    Text(character.name)
                        .font(.headline)
                    idLine
                case .unavailable:
                    Text(.characterTitle(id))
                        .font(.headline)
                    Text(.episodeCharactersUnavailable)
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.7))
                case .loading:
                    // A placeholder bar the height of a name, so the row doesn't jump when it arrives.
                    Text(verbatim: "Character name")
                        .font(.headline)
                        .redacted(reason: .placeholder)
                        .accessibilityHidden(true)
                    idLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var idLine: some View {
        Text(.characterTitle(id))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.primary.opacity(0.7))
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
            EpisodeCharacterRow(id: 1, character: PreviewData.character, isUnavailable: false, portraits: portraits, viewport: .zero) { _ in }
            EpisodeCharacterRow(id: 2, character: nil, isUnavailable: false, portraits: portraits, viewport: .zero) { _ in }
            EpisodeCharacterRow(id: 3, character: nil, isUnavailable: true, portraits: portraits, viewport: .zero) { _ in }
        }
        .navigationDestination(for: CharacterRoute.self) { route in
            CharacterDetailView { screens.makeDetail(route) { try await cast.character(id: route.id) } }
        }
        .task { await portraits.load(for: [PreviewData.character], using: portraitLoader) }
    }
}
#endif
