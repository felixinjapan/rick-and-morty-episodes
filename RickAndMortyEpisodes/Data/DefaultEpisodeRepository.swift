import Foundation
import os

/// Shared by the UI and the background refresh task.
actor DefaultEpisodeRepository: EpisodeRepository, EpisodeCatalogue {
    private let api: any RickAndMortyAPI
    private let store: FileEpisodeStore
    private let now: @Sendable () -> Date
    private let logger = Logger(category: "DefaultEpisodeRepository")
    private var latest: EpisodeSnapshot?
    private var refreshGeneration = 0

    private struct Refresh {
        let token: UUID
        let task: Task<EpisodeSnapshot, any Error>
        var callers = 0
    }

    private var refresh: Refresh?
    var refreshCallers: Int { refresh?.callers ?? 0 }

    init(
        api: any RickAndMortyAPI,
        store: FileEpisodeStore,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.api = api
        self.store = store
        self.now = now
    }

    /// Every save goes through this actor, so once the list is in memory the file can't be newer
    /// and isn't read again.
    func loadCurrentSnapshot() async -> EpisodeSnapshot? {
        if let latest { return latest }
        do {
            let saved = try await store.load()
            // A refresh or page load may have finished while the file was read; keep its newer list.
            if latest == nil { latest = saved }
        } catch {
            logger.error("Failed to read episode cache: \(error.localizedDescription, privacy: .public)")
        }
        return latest
    }

    func knownEpisodeCount() async -> Int? {
        await loadCurrentSnapshot()?.totalCount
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
        // Fewer episodes than when the earlier pages loaded: some were removed, so every later
        // episode moved back and this page would skip one. Start again from a fresh page 1.
        if let current, loaded.totalCount < current.totalCount {
            return try await refreshList()
        }

        // Page records are kept only while they describe the whole list, so a list saved without
        // them (by an earlier version) keeps none and is later refreshed from page 1.
        let earlierPages = current?.pages ?? []
        let pages = earlierPages.count == page - 1
            ? earlierPages + [.init(episodeCount: loaded.episodes.count, revision: loaded.revision)]
            : []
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

    /// Callers that overlap share one request: pull-to-refresh, the banner's Retry and the background
    /// task can all ask at once, and the actor interleaves them at each `await`.
    func refreshList() async throws -> EpisodeSnapshot {
        if refreshCallers == 0 {
            let token = UUID()
            let task = Task {
                defer {
                    if refresh?.token == token { refresh = nil }
                }
                return try await revalidate(token: token)
            }
            refresh = Refresh(token: token, task: task)
        }
        guard let request = refresh else { throw CancellationError() }
        refresh?.callers += 1
        return try await withTaskCancellationHandler {
            try await request.task.value
        } onCancel: {
            Task { await self.leave(request.token) }
        }
    }

    private func leave(_ token: UUID) {
        guard refresh?.token == token else { return }
        refresh?.callers -= 1
        if refresh?.callers == 0 {
            refresh?.task.cancel()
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

    /// The saved pages that can be checked with a revision, from page 1 up to the first one
    /// without. Empty if the page records don't cover the saved list.
    private static func revalidatablePages(of snapshot: EpisodeSnapshot?) -> [EpisodeSnapshot.LoadedPage] {
        guard let snapshot, snapshot.pages.map(\.episodeCount).reduce(0, +) == snapshot.episodes.count else {
            return []
        }
        return Array(snapshot.pages.prefix { $0.revision != nil })
    }

    /// Restarts the list from page 1, fetching it unless `firstPage` already holds it.
    private func saveFirstPage(_ firstPage: EpisodePage?, token: UUID) async throws -> EpisodeSnapshot {
        let firstPage = if let firstPage {
            firstPage
        } else {
            try await translatingErrors(logger: logger) { try await api.episodes(page: 1) }
        }
        guard refresh?.token == token else { throw CancellationError() }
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
    private func save(_ snapshot: EpisodeSnapshot, token: UUID) async throws -> EpisodeSnapshot {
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
