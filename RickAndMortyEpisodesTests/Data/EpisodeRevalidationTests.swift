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

    @Test("New episodes fill the last page and add another, and the loaded pages stay")
    func newEpisodesAtTheEnd() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        // The total is part of every page, so every revision changes.
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 62)))
        await api.setPage(2, .success(.make(ids: 21...40, hasNextPage: true, totalCount: 62)))
        await api.setPage(3, .success(.make(ids: 41...60, hasNextPage: true, totalCount: 62)))
        await api.setPage(4, .success(.make(ids: 61...62, hasNextPage: false, totalCount: 62)))
        for page in 1...4 { await api.setRevision("p\(page)-v2", forPage: page) }

        var snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 3])
        #expect(snapshot.episodes.map(\.id) == Array(1...60))
        #expect(snapshot.nextPage == 4)
        #expect(snapshot.pages.map(\.revision) == ["p1-v2", "p2-v2", "p3-v2"])
        #expect(try await store.loadEpisodes() == snapshot)

        snapshot = try await repository.loadNextPage()
        #expect(snapshot.episodes.map(\.id) == Array(1...62))
        #expect(snapshot.nextPage == nil)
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

    @Test("A page without a revision is downloaded again, and the other pages stay")
    func pageWithoutRevisionIsDownloadedAgain() async throws {
        let api = await makeRevisionedThreePageAPI()
        await api.setRevision(nil, forPage: 2)
        let repository = makeRepository(api: api, store: .makeTemporary())
        try await load(pages: 3, with: repository)

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 3])
        #expect(await api.sentRevisions.suffix(3) == ["p1-v1", nil, "p3-v1"])
        #expect(snapshot.episodes.map(\.id) == Array(1...45))
        #expect(snapshot.nextPage == nil)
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

    @Test("When the server's list ends earlier, the pages after its new last page are dropped")
    func shorterListDropsLaterPages() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 36)))
        await api.setPage(2, .success(.make(ids: 21...36, hasNextPage: false, totalCount: 36)))
        await api.setPage(3, .failure(APIError.http(statusCode: 404)))
        for page in 1...2 { await api.setRevision("p\(page)-v2", forPage: page) }
        advanceClock()

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1, 2, 3, 1, 2])
        #expect(snapshot.episodes.map(\.id) == Array(1...36))
        #expect(snapshot.pages.map(\.revision) == ["p1-v2", "p2-v2"])
        #expect(snapshot.nextPage == nil)
        #expect(snapshot.refreshedAt == fixedDate.addingTimeInterval(60))
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A missing page that the server's list still includes fails the refresh and drops nothing")
    func unexpectedMissingPageKeepsSavedList() async throws {
        let api = await makeRevisionedThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = makeRepository(api: api, store: store)
        try await load(pages: 3, with: repository)
        let saved = try await store.loadEpisodes()
        await api.setPage(3, .failure(APIError.http(statusCode: 404)))

        await #expect(throws: RepositoryError.notFound) {
            try await repository.refreshList()
        }
        #expect(try await store.loadEpisodes() == saved)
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
        let saved = EpisodeSnapshot(episodes: (1...45).map(Episode.make), refreshedAt: fixedDate)
        let repository = makeRepository(api: api, store: try await SwiftDataStore.makeTemporary(containing: saved))

        let snapshot = try await repository.refreshList()

        #expect(await api.sentRevisions == [nil])
        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.pages == [.init(episodeCount: 20, revision: "p1-v1")])
    }
}
