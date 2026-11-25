import SwiftUI

struct EpisodeListView: View {
    let viewModel: EpisodeListViewModel
    let screens: CharacterScreens
    @State private var viewport: CGRect = .zero

    var body: some View {
        NavigationStack {
            screenContent
                .navigationTitle(.episodeListTitle)
                .navigationDestination(for: Episode.self) { episode in
                    EpisodeCharactersView(episode: episode, screens: screens)
                }
                .toolbar {
                    // A status item in the bottom toolbar (as in Mail) instead of a floating label,
                    // so the system bar keeps it legible and it never covers list rows.
                    if let lastRefreshedAt = viewModel.lastRefreshedAt {
                        ToolbarItem(placement: .status) {
                            LastUpdatedLabel(date: lastRefreshedAt, isRefreshing: viewModel.isRefreshing)
                        }
                    }
                }
                .task { await viewModel.start() }
        }
    }

    /// A full-screen error when the first load failed and nothing is cached; otherwise the list.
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

    /// The list's last row: the empty state when the catalogue has no episodes, otherwise the
    /// pagination footer.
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
        } else {
            // The footer's task loads the first page too, so it stays in the list while the
            // spinner below stands in for its own.
            EpisodeListFooter(
                footer: viewModel.footer, isFirstPage: viewModel.isLoadingFirstPage, viewport: viewport
            ) {
                await viewModel.loadNextPage()
            }
            .listRowBackground(viewModel.isLoadingFirstPage ? Color.clear : nil)
            .id(viewModel.episodes.last?.id)
        }
    }

    private var episodeList: some View {
        List {
            if let refreshErrorMessage = viewModel.refreshErrorMessage {
                RefreshErrorBanner(message: refreshErrorMessage) {
                    await viewModel.refresh()
                }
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
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
        .refreshable { await viewModel.refresh() }
        .onChange(of: viewModel.refreshErrorMessage) { _, message in
            // The banner appears above the rows, where VoiceOver focus isn't.
            guard let message else { return }
            AccessibilityNotification.Announcement(
                "\(String(localized: .episodeListRefreshErrorTitle)). \(message)"
            ).post()
        }
        .overlay {
            if viewModel.isLoadingFirstPage {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel(.episodeListLoading)
            }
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
            RefreshErrorBanner(message: RepositoryError.offline.userMessage) {}
        } header: {
            SeasonHeader(season: 1, count: 11)
        }
        Section("Pagination") {
            EpisodeListFooter(footer: .loading(page: 2), isFirstPage: false, viewport: .zero) {}
            EpisodeListFooter(
                footer: .failed(message: RepositoryError.offline.userMessage), isFirstPage: false, viewport: .zero
            ) {}
            EpisodeListFooter(footer: .endReached(count: 51), isFirstPage: false, viewport: .zero) {}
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
    return EpisodeListView(viewModel: root.makeEpisodeListViewModel(), screens: root.characterScreens)
}
#endif
