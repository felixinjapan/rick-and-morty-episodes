import Foundation
import os
import Testing
@testable import RickAndMortyEpisodes

@Suite("Episode refresh with page revisions", TemporaryTestDirectory())
struct EpisodeRevalidationTests {
    private let clock = OSAllocatedUnfairLock(initialState: fixedDate)

    private func makeRepository(
        api: StubAPI,
        store: SwiftDataStore
    ) -> DefaultEpisodeRepository {
        let clock = clock
        return DefaultEpisodeRepository(api: api, store: store, now: { clock.withLock { $0 } })
    }

    private func load(
        pages: Int,
        with repository: DefaultEpisodeRepository
    ) async throws {
        for _ in 1...pages { _ = try await repository.loadNextPage() }
    }

    private func advanceClock() {
        clock.withLock { $0 = fixedDate.addingTimeInterval(60) }
    }

    @Test("Unchanged pages keep every loaded episode and update the refresh time")
    func unchangedKeepsEveryPage() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        advanceClock()

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 3])
        #expect(await api.sentRevisions == [nil, nil, nil, "p1-v1", "p2-v1", "p3-v1"])
        #expect(snapshot.episodes.map(\.id) == Array(1...45))
        #expect(snapshot.nextPage == nil)
        #expect(snapshot.refreshedAt == fixedDate.addingTimeInterval(60))
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("Only the loaded pages are checked, and scrolling continues after them")
    func partialListContinuesPaging() async throws {
        let api = await makeRevisionedThreePageAPI()
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 2, with: repository)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 1, 2])
        #expect(snapshot.episodes.map(\.id) == Array(1...40))
        #expect(snapshot.nextPage == 3)
    }

    @Test("A changed later page is replaced and the other pages stay")
    func changedLaterPageIsReplaced() async throws {
        let api = await makeRevisionedThreePageAPI()
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 3, with: repository)
        let renamed = (21...40).map {
            Episode(id: $0, name: "Renamed \($0)", airDate: nil, code: "S02E\($0)", characterIDs: [1])
        }
        await api.setPage(2, .success(EpisodePage(episodes: renamed, hasNextPage: true, totalCount: 45)))
        await api.setRevision("p2-v2", forPage: 2)

        let snapshot = try await repository.refreshList()

        #expect(snapshot.episodes == (1...20).map(Episode.make) + renamed + (41...45).map(Episode.make))
        #expect(snapshot.pages.map(\.revision) == ["p1-v1", "p2-v2", "p3-v1"])
        #expect(snapshot.nextPage == nil)
    }

    @Test("A new total on page 1 restarts the list from that page without checking the rest")
    func changedTotalRestarts() async throws {
        let api = await makeRevisionedThreePageAPI()
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 3, with: repository)
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        await api.setRevision("p1-v2", forPage: 1)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.nextPage == 2)
        #expect(snapshot.totalCount == 46)
        #expect(snapshot.pages == [.init(episodeCount: 20, revision: "p1-v2")])
    }

    @Test("A page loaded on scroll while the refresh runs is kept", .timeLimit(.minutes(1)))
    func pageLoadedDuringRefreshIsKept() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 2, with: repository)
        let gate = Gate()
        await api.holdPage(2, until: gate)

        let refresh = Task { try await repository.refreshList() }
        while await api.requestedPages.count < 4 { await Task.yield() }
        let scrolled = try await repository.loadNextPage()
        await gate.open()
        let snapshot = try await refresh.value

        #expect(scrolled.episodes.map(\.id) == Array(1...45))
        #expect(await api.requestedPages == [1, 2, 1, 2, 3])
        #expect(snapshot.episodes.map(\.id) == Array(1...45))
        #expect(snapshot.nextPage == nil)
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A page loaded on scroll is dropped if the refresh changed the order before it", .timeLimit(.minutes(1)))
    func pageLoadedDuringReorderIsDropped() async throws {
        let api = StubAPI(pages: [
            1: .success(EpisodePage(episodes: [1, 2].map(Episode.make), hasNextPage: true, totalCount: 4)),
            2: .success(EpisodePage(episodes: [3, 4].map(Episode.make), hasNextPage: false, totalCount: 4)),
        ])
        await api.setRevision("p1-v1", forPage: 1)
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 1, with: repository)
        let gate = Gate()
        await api.holdPage(1, until: gate)
        await api.setPage(1, .success(EpisodePage(
            episodes: [1, 3].map(Episode.make), hasNextPage: true, totalCount: 4
        )))
        await api.setRevision("p1-v2", forPage: 1)

        let refresh = Task { try await repository.refreshList() }
        while await api.requestedPages.count < 2 { await Task.yield() }
        _ = try await repository.loadNextPage()
        await gate.open()
        let snapshot = try await refresh.value

        #expect(snapshot.episodes.map(\.id) == [1, 3])
        #expect(snapshot.nextPage == 2)
    }

    @Test("A new total found on a later page restarts the list from a fresh page 1")
    func changedTotalOnLaterPageRestarts() async throws {
        let api = await makeRevisionedThreePageAPI()
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 3, with: repository)
        // Page 1 was confirmed unchanged just before an episode was added, so the new total first
        // shows on page 2.
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        await api.setPage(2, .success(.make(ids: 21...40, hasNextPage: true, totalCount: 46)))
        await api.setRevision("p2-v2", forPage: 2)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 1])
        #expect(await api.sentRevisions.suffix(3) == ["p1-v1", "p2-v1", nil])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.totalCount == 46)
    }

    @Test("A later page with a different number of episodes restarts the list, even when the total is the same")
    func changedPageSizeRestarts() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        await api.setPage(2, .success(.make(ids: 21...39, hasNextPage: true)))
        await api.setRevision("p2-v2", forPage: 2)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 1])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.nextPage == 2)
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("Checked pages that repeat an episode restart the list from a fresh page 1")
    func repeatedEpisodeAcrossPagesRestarts() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 2, with: repository)
        // Page 1 was confirmed unchanged just before episode 0 was added at the front and another
        // removed, so the total stays the same and page 2 repeats episode 20.
        await api.setPage(1, .success(.make(ids: 0...19, hasNextPage: true)))
        await api.setPage(2, .success(.make(ids: 20...39, hasNextPage: true)))
        await api.setRevision("p2-v2", forPage: 2)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 1, 2, 1])
        #expect(snapshot.episodes.map(\.id) == Array(0...19))
        #expect(snapshot.nextPage == 2)
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A refresh keeps the pages before one without a revision, which loads again on scroll")
    func pageWithoutRevisionLoadsAgain() async throws {
        let api = await makeRevisionedThreePageAPI()
        await api.setRevision(nil, forPage: 2)
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 3, with: repository)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.nextPage == 2)
        #expect(snapshot.pages == [.init(episodeCount: 20, revision: "p1-v1")])
    }

    @Test("A failed check saves nothing, so the saved list and its time stay")
    func failedCheckKeepsSavedList() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        let saved = try await store.loadEpisodes()
        await api.setPage(2, .failure(APIError.http(statusCode: 500)))
        advanceClock()

        await #expect(throws: RepositoryError.serverUnavailable) {
            try await repository.refreshList()
        }
        #expect(try await store.loadEpisodes() == saved)
        #expect(await repository.loadCurrentSnapshot() == saved)
        #expect(saved?.refreshedAt == fixedDate)
    }

    @Test("Revisions are saved, so a new process, like the background task, can check the pages")
    func revisionsSurviveRelaunch() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        try await load(pages: 3, with: makeRepository(api: api, store: store))

        let snapshot = try await makeRepository(api: api, store: store).refreshList()

        #expect(await api.sentRevisions.suffix(3) == ["p1-v1", "p2-v1", "p3-v1"])
        #expect(snapshot.episodes.map(\.id) == Array(1...45))
    }

    @Test("A list without page records is refreshed from page 1")
    func listWithoutPageRecords() async throws {
        let api = await makeRevisionedThreePageAPI()
        let saved = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let repository = makeRepository(api: api, store: try await SwiftDataStore.makeTemporary(containing: saved))

        let snapshot = try await repository.refreshList()

        #expect(await api.sentRevisions == [nil])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.pages == [.init(episodeCount: 20, revision: "p1-v1")])
    }
}
