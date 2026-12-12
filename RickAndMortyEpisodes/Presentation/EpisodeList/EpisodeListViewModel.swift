import Foundation
import Observation

@MainActor
@Observable
final class EpisodeListViewModel {
    enum Footer: Equatable {
        /// The cache hasn't been checked yet, or the error is shown full screen.
        case none
        case loading(page: Int)
        case failed(message: String)
        case endReached(count: Int)
    }

    struct SeasonGroup: Identifiable, Equatable {
        let season: Int?
        let episodes: [Episode]
        var id: Int? { season }

        private var sortOrder: Int {
            season ?? .max
        }

        static func grouped(bySeason episodes: [Episode]) -> [Self] {
            Dictionary(grouping: episodes, by: \.seasonNumber)
                .map { season, episodes in
                    Self(season: season, episodes: episodes)
                }
                .sorted { $0.sortOrder < $1.sortOrder }
        }
    }

    private enum CacheCheck { case notStarted, checking, done }

    private enum LoadState {
        enum Retry { case nextPage, refresh }
        case idle
        case loadingPage
        /// A refresh of an empty list can fail while a page is still loading; the failure is kept.
        case failed(message: String, retry: Retry)
    }

    // What the screen shows.
    private(set) var seasonGroups: [SeasonGroup] = []
    private(set) var refreshErrorMessage: String?
    /// The list's `.id`.
    /// Changes when returning to the app replaced loaded rows with a shorter list, so SwiftUI
    /// rebuilds it from the top instead of landing mid-list.
    private(set) var listIdentity = 0
    var episodes: [Episode] { snapshot?.episodes ?? [] }
    var lastRefreshedAt: Date? { snapshot?.refreshedAt }
    var isRefreshing: Bool { activeRefreshCount > 0 }

    // The list, and what is loading or has failed.
    private var snapshot: EpisodeSnapshot?
    private var cacheCheck = CacheCheck.notStarted
    private var loadState = LoadState.idle
    /// A count, not a flag: refreshes can overlap, and the indicator stays until the last one ends.
    private var activeRefreshCount = 0
    /// Goes up every time the list changes, so an older page request can ignore its outcome.
    private var listGeneration = 0

    private let repository: any EpisodeRepository
    private let refreshPolicy: EpisodeRefreshPolicy
    private let now: () -> Date

    init(
        repository: any EpisodeRepository,
        refreshPolicy: EpisodeRefreshPolicy,
        now: @escaping () -> Date = { .now }
    ) {
        self.repository = repository
        self.refreshPolicy = refreshPolicy
        self.now = now
    }

    var footer: Footer {
        guard cacheCheck == .done, emptyListErrorMessage == nil else { return .none }
        if case .failed(let message, _) = loadState { return .failed(message: message) }
        if let nextPage { return .loading(page: nextPage) }
        return .endReached(count: episodes.count)
    }

    var emptyListErrorMessage: String? {
        guard episodes.isEmpty, case .failed(let message, _) = loadState else { return nil }
        return message
    }

    var isCatalogueEmpty: Bool {
        footer == .endReached(count: 0)
    }

    var isLoadingFirstPage: Bool {
        if case .loading = footer { episodes.isEmpty } else { false }
    }

    /// Runs once per window: shows the saved list, then refreshes it if it is old.
    func start() async {
        guard cacheCheck == .notStarted else { return }
        cacheCheck = .checking

        if let snapshot = await repository.loadCurrentSnapshot() {
            apply(snapshot)
        }
        cacheCheck = .done

        if isStale {
            // Its own task, so opening an episode (which cancels the view's `.task`) doesn't cancel the refresh.
            await Task { await refresh() }.value
        }
    }

    /// Runs when the app becomes active: picks up a newer saved list, and refreshes if it is old.
    func refreshIfNeeded() async {
        guard cacheCheck == .done, !isRefreshing else { return }
        let rowsBefore = episodes.count
        // The background task may have saved a newer list while the app was away.
        if let snapshot = await repository.loadCurrentSnapshot(),
           snapshot.refreshedAt > (lastRefreshedAt ?? .distantPast) {
            apply(snapshot)
        }
        // Recheck: another check may have started a refresh while this one read the cache.
        if isStale, !isRefreshing {
            await refresh()
        }
        if episodes.count < rowsBefore {
            listIdentity += 1
        }
    }

    /// Loads the next page and adds it to the list; ignored while a page is already loading.
    func loadNextPage() async {
        if case .loadingPage = loadState { return }
        guard let requestedPage = nextPage else { return }
        loadState = .loadingPage
        let generation = listGeneration
        let repository = self.repository

        // Its own task, so scrolling the loading row away (which cancels that row's `.task`) doesn't
        // cancel the request.
        let result = await Task { try await repository.loadNextPage() }.result

        guard generation == listGeneration else {
            // A refresh replaced the list while this page loaded.
            // If the new list still waits for the same page, the loading row's task won't run again,
            // so ask for it here.
            if case .idle = loadState, nextPage == requestedPage {
                await loadNextPage()
            }
            return
        }

        switch result {
        case .success(let list):
            apply(list)
            // The list started over and waits for the same page, so the loading row's task won't run again.
            if nextPage == requestedPage {
                await loadNextPage()
            }
        case .failure(let error):
            if error is CancellationError {
                // A refresh may have failed meanwhile; keep its error.
                if case .loadingPage = loadState { loadState = .idle }
            } else {
                loadState = .failed(message: error.userMessage, retry: .nextPage)
            }
        }
    }

    /// Repeats whichever load failed: the refresh or the next page.
    func retryFailedLoad() async {
        guard case .failed(_, let retry) = loadState else { return }
        switch retry {
        case .refresh: await refresh()
        case .nextPage: await loadNextPage()
        }
    }

    /// Asks the server for changes; the old list stays on screen if this fails.
    func refresh() async {
        activeRefreshCount += 1
        defer { activeRefreshCount -= 1 }

        do {
            let snapshot = try await repository.refreshList()
            apply(snapshot)
        } catch is CancellationError {
            // The gesture or view went away; nothing to report.
        } catch {
            if episodes.isEmpty {
                loadState = .failed(message: error.userMessage, retry: .refresh)
            } else {
                refreshErrorMessage = error.userMessage
            }
        }
    }

    private var nextPage: Int? {
        guard let snapshot else { return 1 }
        return snapshot.nextPage
    }

    private var isStale: Bool {
        refreshPolicy.isStale(refreshedAt: lastRefreshedAt, now: now())
    }

    /// Shows the snapshot and resets the page loading state.
    private func apply(_ snapshot: EpisodeSnapshot) {
        // Only successful revalidation clears a refresh error.
        if snapshot.refreshedAt != lastRefreshedAt {
            refreshErrorMessage = nil
        }

        listGeneration += 1
        self.snapshot = snapshot
        seasonGroups = SeasonGroup.grouped(bySeason: snapshot.episodes)
        loadState = .idle
    }
}
