import SwiftUI

struct EpisodeListView: View {
    private static let placeholderEpisode = Episode(
        id: 0, name: "Episode name", airDate: nil, code: "S00E00", characterIDs: []
    )

    @Environment(\.scenePhase) private var scenePhase
    @State private var lazyViewModel: LazyValue<EpisodeListViewModel>
    private let screens: CharacterScreens

    init(screens: CharacterScreens, makeViewModel: @escaping @MainActor () -> EpisodeListViewModel) {
        self.screens = screens
        _lazyViewModel = State(initialValue: LazyValue(makeViewModel))
    }

    private var viewModel: EpisodeListViewModel { lazyViewModel.value }

    var body: some View {
        NavigationStack {
            screenContent
                .navigationTitle(.episodeListTitle)
                .navigationDestination(for: Episode.self) { episode in
                    CharacterListView(episode: episode, screens: screens)
                }
                .toolbar {
                    // A toolbar item, not a floating label, so it stays legible and never covers list rows.
                    if let lastRefreshedAt = viewModel.lastRefreshedAt {
                        ToolbarItem(placement: .status) {
                            LastUpdatedLabel(date: lastRefreshedAt, isRefreshing: viewModel.isRefreshing)
                        }
                    }
                }
                .task { await viewModel.start() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { Task { await viewModel.refreshIfNeeded() } }
        }
    }

    @ViewBuilder
    private var screenContent: some View {
        if let message = viewModel.emptyListErrorMessage {
            ContentUnavailableView {
                Label(.episodeListLoadErrorTitle, systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(.commonRetry) { Task { await viewModel.retryFailedLoad() } }
                    .buttonStyle(.bordered)
            }
            .accessibilityIdentifier("episodeList.loadError")
        } else {
            episodeList
        }
    }

    @ViewBuilder
    private var emptyStateOrFooter: some View {
        if viewModel.isCatalogueEmpty {
            // A row, not an overlay, so the list can still be pulled down to refresh.
            ContentUnavailableView {
                Label(.episodeListEmptyTitle, systemImage: "tv.slash")
            } description: {
                Text(.episodeListEmptyDescription)
            }
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("episodeList.empty")
        } else if case .loading(let page) = viewModel.footer {
            // List creates these rows as they near the screen, so this starts the next page before
            // the user reaches the bottom.
            ForEach(0..<8, id: \.self) { row in
                EpisodeRow(episode: Self.placeholderEpisode)
                    .redacted(reason: .placeholder)
                    // VoiceOver reads one loading label instead of every placeholder.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(viewModel.isLoadingFirstPage ? .episodeListLoading : .episodeListLoadingMore)
                    .accessibilityHidden(row > 0)
                    .task(id: page) { await viewModel.loadNextPage() }
            }
        } else {
            EpisodeListFooter(footer: viewModel.footer) {
                await viewModel.loadNextPage()
            }
            .id(viewModel.episodes.last?.id)
        }
    }

    private var episodeList: some View {
        List {
            if let refreshErrorMessage = viewModel.refreshErrorMessage {
                RefreshErrorBanner(message: refreshErrorMessage)
            }

            ForEach(viewModel.seasonGroups) { group in
                Section {
                    ForEach(group.episodes) { episode in
                        NavigationLink(value: episode) {
                            EpisodeRow(episode: episode)
                        }
                        .accessibilityIdentifier("episode.row.\(episode.id)")
                    }
                } header: {
                    SeasonHeader(season: group.season, count: group.episodes.count)
                }
            }

            emptyStateOrFooter
        }
        .id(viewModel.listIdentity)
        .refreshable { await viewModel.refresh() }
        .onChange(of: viewModel.refreshErrorMessage) { _, message in
            // The banner appears above the rows, where VoiceOver focus isn't.
            guard let message else { return }
            AccessibilityNotification.Announcement(
                "\(String(localized: .episodeListRefreshErrorTitle)). \(message)"
            ).post()
        }
    }
}

#if DEBUG
#Preview("Loaded") {
    episodeListPreview()
}

#Preview("Offline") {
    episodeListPreview(networkUnavailable: true)
}

#Preview("Episode list components") {
    let date = Date(timeIntervalSince1970: 1_385_942_400)
    List {
        Section {
            RefreshErrorBanner(message: RepositoryError.offline.userMessage)
        } header: {
            SeasonHeader(season: 1, count: 11)
        }
        Section("Pagination") {
            EpisodeListFooter(footer: .failed(message: RepositoryError.offline.userMessage)) {}
            EpisodeListFooter(footer: .endReached(count: 51)) {}
        }
        Section("Refresh status") {
            LastUpdatedLabel(date: date, isRefreshing: false)
            LastUpdatedLabel(date: date, isRefreshing: true)
        }
    }
}

@MainActor
private func episodeListPreview(networkUnavailable: Bool = false) -> some View {
    let configuration = AppConfiguration.production
    let repositories = AppDependencies.makePreviewRepositories(
        configuration: configuration, networkUnavailable: networkUnavailable
    )
    let root = AppRoot(
        repositories: repositories,
        exporter: AppDependencies.makePreviewExporter().export,
        freshnessInterval: configuration.freshnessInterval
    )
    return EpisodeListView(screens: root.characterScreens, makeViewModel: root.makeEpisodeListViewModel)
}
#endif
