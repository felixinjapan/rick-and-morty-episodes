import Foundation
import os

actor DefaultEpisodeRepository: EpisodeRepository {
    private let api: any RickAndMortyAPI
    private let store: SwiftDataStore
    private let now: @Sendable () -> Date
    private let logger = Logger(category: "DefaultEpisodeRepository")
    private var latest: EpisodeSnapshot?
    /// Goes up when a refresh replaces the list, so a page still loading for the old list is dropped.
    private var refreshGeneration = 0

    /// The refresh that is running, if any.
    /// Its token tells a cancelled refresh that a newer one has taken over, so the old one stops.
    private var refresh: (token: UUID, task: Task<EpisodeSnapshot, any Error>)?
    /// How many times `refreshList()` was called; lets tests wait until overlapping callers joined.
    private(set) var refreshCalls = 0

    init(
        api: any RickAndMortyAPI,
        store: SwiftDataStore,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.api = api
        self.store = store
        self.now = now
    }

    /// Every save goes through this actor, so once the list is in memory the database can't be newer
    /// and isn't read again.
    func loadCurrentSnapshot() async -> EpisodeSnapshot? {
        if let latest { return latest }
        do {
            let saved = try await store.loadEpisodes()
            // A refresh or page load may have finished while the database was read; keep its newer list.
            if latest == nil { latest = saved }
        } catch {
            logger.error("Failed to read episode cache: \(error.localizedDescription, privacy: .public)")
        }
        return latest
    }

    func loadNextPage() async throws -> EpisodeSnapshot {
        let current = await loadCurrentSnapshot()
        if let current, current.nextPage == nil { return current }
        let page = current?.nextPage ?? 1
        let generation = refreshGeneration

        let loaded = try await translatingErrors(logger: logger) { try await api.episodes(page: page) }

        // A refresh replaced the list while this page loaded: drop the page, don't save over it.
        if let latest, generation != refreshGeneration || latest != current {
            return latest
        }
        let pages = (current?.pages ?? []) + [.init(episodeCount: loaded.episodes.count, revision: loaded.revision)]
        let snapshot = EpisodeSnapshot(
            episodes: (current?.episodes ?? []) + loaded.episodes,
            nextPage: loaded.hasNextPage ? page + 1 : nil,
            totalCount: loaded.totalCount,
            refreshedAt: current?.refreshedAt ?? now(),
            pages: pages
        )
        latest = snapshot
        await persist(snapshot)
        return snapshot
    }

    /// Overlapping callers share one request.
    /// Cancelling any caller cancels it for all; a later call starts a new one.
    func refreshList() async throws -> EpisodeSnapshot {
        refreshCalls += 1
        let request: (token: UUID, task: Task<EpisodeSnapshot, any Error>)
        if let refresh, !refresh.task.isCancelled {
            request = refresh
        } else {
            let token = UUID()
            request = (token, Task {
                defer {
                    if refresh?.token == token { refresh = nil }
                }
                return try await revalidate(token: token)
            })
            refresh = request
        }
        return try await withTaskCancellationHandler {
            try await request.task.value
        } onCancel: {
            request.task.cancel()
        }
    }

    /// Asks the server about each loaded page, sending the revision it was saved with:
    /// - Unchanged (304): the saved episodes stay.
    /// - Changed, with the same total and page size: that page's episodes are replaced.
    /// - The total or a page size changed: episodes moved between pages, so the list restarts
    ///   from a fresh page 1.
    /// Any failure throws before anything is saved, so the saved list and its time stay.
    private func revalidate(token: UUID) async throws -> EpisodeSnapshot {
        // Read the saved list first: in a new process (the background task) memory is still empty.
        let current = await loadCurrentSnapshot()
        var pages: [EpisodeSnapshot.LoadedPage] = []
        var episodes: [Episode] = []
        var lastFreshPage: (number: Int, page: EpisodePage)?

        for (index, saved) in Self.revalidatablePages(of: current).enumerated() {
            let number = index + 1
            let fresh = try await translatingErrors(logger: logger) {
                try await api.episodes(page: number, ifNoneMatch: saved.revision)
            }
            guard refresh?.token == token else { throw CancellationError() }
            guard let current else { break }

            if let fresh {
                guard fresh.totalCount == current.totalCount, fresh.episodes.count == saved.episodeCount else {
                    return try await saveFirstPage(number == 1 ? fresh : nil, token: token)
                }
                episodes += fresh.episodes
                pages.append(.init(episodeCount: fresh.episodes.count, revision: fresh.revision))
                lastFreshPage = (number, fresh)
            } else {
                episodes += current.episodes.dropFirst(episodes.count).prefix(saved.episodeCount)
                pages.append(saved)
            }
        }

        guard let current, !pages.isEmpty else { return try await saveFirstPage(nil, token: token) }

        // Pages loaded on scroll while this refresh ran are kept: they came after `current`, from
        // the same catalogue, so they are as fresh as the pages just checked.
        if pages.count == current.pages.count, let latest,
           latest.totalCount == current.totalCount, latest.pages.count > current.pages.count,
           latest.episodes.starts(with: current.episodes, by: { $0.id == $1.id }) {
            return try await save(EpisodeSnapshot(
                episodes: episodes + latest.episodes.dropFirst(current.episodes.count),
                nextPage: latest.nextPage,
                totalCount: current.totalCount,
                refreshedAt: now(),
                pages: pages + latest.pages.dropFirst(current.pages.count)
            ), token: token)
        }

        let nextPage: Int? = if pages.count < current.pages.count {
            // Pages saved without a revision weren't checked, so they load again on scroll.
            pages.count + 1
        } else if let lastFreshPage, lastFreshPage.number == pages.count {
            lastFreshPage.page.hasNextPage ? pages.count + 1 : nil
        } else {
            current.nextPage
        }
        return try await save(EpisodeSnapshot(
            episodes: episodes,
            nextPage: nextPage,
            totalCount: current.totalCount,
            refreshedAt: now(),
            pages: pages
        ), token: token)
    }

    /// The saved pages that can be checked with a revision, from page 1 up to the first one without.
    /// Empty if the page records don't cover the saved list.
    private static func revalidatablePages(of snapshot: EpisodeSnapshot?) -> [EpisodeSnapshot.LoadedPage] {
        guard let snapshot, snapshot.pages.map(\.episodeCount).reduce(0, +) == snapshot.episodes.count else {
            return []
        }
        return Array(snapshot.pages.prefix { $0.revision != nil })
    }

    /// Restarts the list from page 1, downloading it unless it was just fetched.
    private func saveFirstPage(
        _ firstPage: EpisodePage?,
        token: UUID
    ) async throws -> EpisodeSnapshot {
        let firstPage = if let firstPage {
            firstPage
        } else {
            try await translatingErrors(logger: logger) { try await api.episodes(page: 1) }
        }
        guard refresh?.token == token else { throw CancellationError() }
        // Don't rely on `hasNextPage` alone: an empty page, or one with every episode, is the last.
        let hasMore = firstPage.hasNextPage && !firstPage.episodes.isEmpty
            && firstPage.episodes.count < firstPage.totalCount
        return try await save(EpisodeSnapshot(
            episodes: firstPage.episodes,
            nextPage: hasMore ? 2 : nil,
            totalCount: firstPage.totalCount,
            refreshedAt: now(),
            pages: [.init(episodeCount: firstPage.episodes.count, revision: firstPage.revision)]
        ), token: token)
    }

    /// Once every response has arrived, the result is saved even if callers cancel while the write
    /// is pending.
    private func save(
        _ snapshot: EpisodeSnapshot,
        token: UUID
    ) async throws -> EpisodeSnapshot {
        refreshGeneration += 1
        latest = snapshot
        await persist(snapshot)
        guard refresh?.token == token else { throw CancellationError() }
        return snapshot
    }

    /// A failed save only costs offline availability, so it is logged, not shown to the user.
    private func persist(_ snapshot: EpisodeSnapshot) async {
        do {
            try await store.save(snapshot)
        } catch {
            logger.error("Failed to save episode cache: \(error.localizedDescription, privacy: .public)")
        }
    }
}
