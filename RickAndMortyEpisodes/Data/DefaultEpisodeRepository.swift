import Foundation
import os

actor DefaultEpisodeRepository: EpisodeRepository {
    /// The token tells a cancelled refresh that a newer one has taken over, so the old one stops.
    private struct RunningRefresh {
        let token: UUID
        let task: Task<EpisodeSnapshot, any Error>
    }

    private let api: any RickAndMortyAPI
    private let store: SwiftDataStore
    private let now: @Sendable () -> Date
    private let logger = Logger(category: "DefaultEpisodeRepository")
    private var latest: EpisodeSnapshot?
    /// Goes up when a refresh replaces the list, so a page still loading for the old list is dropped.
    private var refreshGeneration = 0

    /// The refresh that is running, if any.
    private var refresh: RunningRefresh?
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

    /// Looks in memory first, then in the database.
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

    /// The cache holds one list and the number of its next page, so that page is never cached yet.
    func loadNextPage() async throws -> EpisodeSnapshot {
        // Cache: the list so far tells which page comes next, if any.
        let current = await loadCurrentSnapshot()
        if let current, current.nextPage == nil { return current }
        let page = current?.nextPage ?? 1
        let generation = refreshGeneration

        // API: download that page.
        let loaded = try await translatingErrors(logger: logger) { try await api.episodes(page: page) }

        // A refresh or another page load changed the list meanwhile: drop this page, don't save over it.
        let listChanged = generation != refreshGeneration || latest != current
        if listChanged, let latest { return latest }

        // Save the longer list, or a new one on first launch.
        guard let current else {
            return await save(EpisodeSnapshot(firstPage: loaded, refreshedAt: now()))
        }
        return await save(current.appending(loaded, page: page))
    }

    /// Overlapping callers share one refresh.
    /// Cancelling any caller cancels it for all; a later call starts a new one.
    func refreshList() async throws -> EpisodeSnapshot {
        refreshCalls += 1
        let request: RunningRefresh
        if let refresh, !refresh.task.isCancelled {
            request = refresh
        } else {
            let token = UUID()
            request = RunningRefresh(token: token, task: Task {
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
    /// - Changed, or saved without a revision: that page's episodes are replaced.
    /// - A changed page that is now the last one ends the check: later pages no longer exist.
    /// New episodes are only added at the end, so the loaded pages always line up.
    /// Any failure throws before anything is saved, so the saved list and its time stay.
    private func revalidate(token: UUID) async throws -> EpisodeSnapshot {
        // Read the saved list first: in a new process (the background task) memory is still empty.
        guard let current = await loadCurrentSnapshot(), !current.pages.isEmpty else {
            let firstPage = try await translatingErrors(logger: logger) { try await api.episodes(page: 1) }
            guard refresh?.token == token else { throw CancellationError() }
            return try await commit(EpisodeSnapshot(firstPage: firstPage, refreshedAt: now()), token: token)
        }

        var checked = EpisodeSnapshot.CheckedPages()
        for (index, savedPage) in current.pages.enumerated() {
            let response = try await translatingErrors(logger: logger) {
                try await api.episodes(page: index + 1, ifNoneMatch: savedPage.revision)
            }
            guard refresh?.token == token else { throw CancellationError() }

            if let response {
                checked.addChanged(response)
            } else {
                checked.addUnchanged(savedPage, from: current)
            }
            if checked.reachedEnd { break }
        }
        return try await commit(current.refreshed(with: checked, keepingPagesOf: latest, at: now()), token: token)
    }

    /// Saves a refreshed list, and drops any page still loading for the old one.
    /// Once every response has arrived, the result is saved even if callers cancel while the write
    /// is pending.
    private func commit(
        _ snapshot: EpisodeSnapshot,
        token: UUID
    ) async throws -> EpisodeSnapshot {
        refreshGeneration += 1
        await save(snapshot)
        guard refresh?.token == token else { throw CancellationError() }
        return snapshot
    }

    /// Makes the list the current one, saves it and returns it.
    /// A failed save only costs offline availability, so it is logged, not shown to the user.
    @discardableResult
    private func save(_ snapshot: EpisodeSnapshot) async -> EpisodeSnapshot {
        latest = snapshot
        do {
            try await store.save(snapshot)
        } catch {
            logger.error("Failed to save episode cache: \(error.localizedDescription, privacy: .public)")
        }
        return snapshot
    }
}
