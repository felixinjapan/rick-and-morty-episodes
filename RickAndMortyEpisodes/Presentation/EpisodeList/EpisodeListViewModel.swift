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
        var id: Int { season ?? .max }
    }

    private var snapshot: EpisodeSnapshot?
    var episodes: [Episode] { snapshot?.episodes ?? [] }
    private(set) var seasonGroups: [SeasonGroup] = []
    var lastRefreshedAt: Date? { snapshot?.refreshedAt }
    var isRefreshing: Bool { activeRefreshCount > 0 }
    private(set) var refreshErrorMessage: String?
    /// The list's `.id`.
    /// Changes when returning to the app replaced loaded rows with a shorter list, so SwiftUI
    /// rebuilds it from the top instead of landing mid-list.
    private(set) var listIdentity = 0

    private struct LoadFailure {
        enum Retry { case nextPage, refresh }
        let message: String
        let retry: Retry
    }

    private var loadFailure: LoadFailure?
    private var isLoadingPage = false
    private var hasStarted = false
    private var hasCheckedCache = false
    /// A count, not a flag: refreshes can overlap, and the indicator stays until the last one ends.
    private var activeRefreshCount = 0
    /// Incremented whenever the list is replaced, so an older page request can ignore its outcome.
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

    var emptyListErrorMessage: String? {
        episodes.isEmpty ? loadFailure?.message : nil
    }

    private var nextPage: Int? {
        guard let snapshot else { return 1 }
        return snapshot.nextPage
    }

    var footer: Footer {
        guard hasCheckedCache, emptyListErrorMessage == nil else { return .none }
        if let loadFailure { return .failed(message: loadFailure.message) }
        if let nextPage { return .loading(page: nextPage) }
        return .endReached(count: episodes.count)
    }

    var isCatalogueEmpty: Bool {
        footer == .endReached(count: 0)
    }

    var isLoadingFirstPage: Bool {
        if case .loading = footer { episodes.isEmpty } else { false }
    }

    // MARK: - Lifecycle

    /// Runs once per window: shows the saved list, then refreshes it if it is old.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true

        if let snapshot = await repository.loadCurrentSnapshot() {
            apply(snapshot)
        }
        hasCheckedCache = true

        if isStale {
            // Its own task, so opening an episode (which cancels the view's `.task`) doesn't cancel the refresh.
            await Task { await refresh() }.value
        }
    }

    /// Runs when the app becomes active: picks up a newer saved list, and refreshes if it is old.
    func refreshIfNeeded() async {
        guard hasCheckedCache, !isRefreshing else { return }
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

    // MARK: - Paging

    /// Loads the next page and adds it to the list; ignored while a page is already loading.
    func loadNextPage() async {
        guard !isLoadingPage, let requestedPage = nextPage else { return }
        isLoadingPage = true
        loadFailure = nil
        let generation = listGeneration
        let repository = self.repository

        // Its own task, so scrolling the footer away (which cancels the view's `.task`) doesn't
        // cancel the request.
        let result = await Task { try await repository.loadNextPage() }.result

        guard generation == listGeneration else {
            // A refresh replaced the list while this page loaded.
            // If the new list still waits for the same page, the footer's task won't run again, so
            // ask for it here.
            if !isLoadingPage, loadFailure == nil, nextPage == requestedPage {
                await loadNextPage()
            }
            return
        }

        switch result {
        case .success(let list):
            apply(list)
        case .failure(let error):
            isLoadingPage = false
            guard !(error is CancellationError) else { return }
            loadFailure = LoadFailure(message: error.userMessage, retry: .nextPage)
        }
    }

    // MARK: - Refresh

    /// Repeats whichever load failed: the refresh or the next page.
    func retryFailedLoad() async {
        switch loadFailure?.retry {
        case .refresh: await refresh()
        case .nextPage, nil: await loadNextPage()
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
                loadFailure = LoadFailure(message: error.userMessage, retry: .refresh)
            } else {
                refreshErrorMessage = error.userMessage
            }
        }
    }

    private var isStale: Bool {
        refreshPolicy.isStale(refreshedAt: lastRefreshedAt, now: now())
    }

    /// Shows a new version of the list and clears the state of the old one.
    private func apply(_ snapshot: EpisodeSnapshot) {
        // Only a new fetch of page 1 makes the data fresh; a page added to the same list doesn't,
        // so a refresh error stays until then.
        if snapshot.refreshedAt != lastRefreshedAt {
            refreshErrorMessage = nil
        }
        listGeneration += 1
        self.snapshot = snapshot
        seasonGroups = Dictionary(grouping: snapshot.episodes, by: \.seasonNumber)
            .map { SeasonGroup(season: $0.key, episodes: $0.value) }
            .sorted { ($0.season ?? .max) < ($1.season ?? .max) }
        loadFailure = nil
        isLoadingPage = false
    }
}
