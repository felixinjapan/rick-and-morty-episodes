import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("Episode repository", TemporaryTestDirectory())
struct EpisodeRepositoryTests {
    @Test("Refresh makes one request and replaces the cache with page 1")
    func refreshReplacesCachedPagesWhenCatalogueIsUnchanged() async throws {
        let api = makeThreePageAPI()
        let freshFirstPage = (1...20).map {
            Episode(id: $0, name: "Renamed \($0)", airDate: nil, code: "S01E\($0)", characterIDs: [1])
        }
        await api.setPage(1, .success(EpisodePage(episodes: freshFirstPage, hasNextPage: true, totalCount: 45)))
        let previous = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let store = try await SwiftDataStore.makeTemporary(containing: previous)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        let snapshot = try await repository.refreshList()

        #expect(await api.requestedPages == [1])
        #expect(snapshot.episodes == freshFirstPage)
        #expect(snapshot.nextPage == 2)
        #expect(snapshot.refreshedAt == fixedDate.addingTimeInterval(60))
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A bigger catalogue while paging keeps the loaded pages, because new episodes are added at the end")
    func pagingWhenCatalogueGrew() async throws {
        let api = makeThreePageAPI()
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })
        var snapshot = try await repository.loadNextPage()
        snapshot = try await repository.loadNextPage()
        await api.setPage(3, .success(.make(ids: 41...46, hasNextPage: false, totalCount: 46)))

        snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes.map(\.id) == Array(1...46))
        #expect(snapshot.totalCount == 46)
        #expect(await api.requestedPages == [1, 2, 3])
    }

    @Test("An episode added at the front while paging doesn't show another one twice")
    func pagingWhenEpisodeAddedAtFront() async throws {
        let api = makeThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })
        _ = try await repository.loadNextPage()
        // The new episode 0 pushes every other episode one place down.
        await api.setPage(1, .success(.make(ids: 0...19, hasNextPage: true, totalCount: 46)))
        await api.setPage(2, .success(.make(ids: 20...39, hasNextPage: true, totalCount: 46)))
        await api.setPage(3, .success(.make(ids: 40...45, hasNextPage: false, totalCount: 46)))

        var snapshot = try await repository.loadNextPage()
        #expect(snapshot.episodes.map(\.id) == Array(0...19))
        #expect(snapshot.nextPage == 2)

        snapshot = try await repository.loadNextPage()
        snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes.map(\.id) == Array(0...45))
        #expect(snapshot.nextPage == nil)
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A server that always repeats an episode fails the page instead of loading forever")
    func pageAlwaysRepeatsAnEpisode() async throws {
        let api = makeThreePageAPI()
        await api.setPage(2, .success(.make(ids: 20...39, hasNextPage: true)))
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })
        let firstPage = try await repository.loadNextPage()

        await #expect(throws: RepositoryError.unreadableData) { try await repository.loadNextPage() }

        #expect(await repository.loadCurrentSnapshot()?.episodes == firstPage.episodes)
    }

    @Test("Paging continues from the saved list, so a new launch doesn't start again from page 1")
    func pagingContinuesFromSavedList() async throws {
        let api = makeThreePageAPI()
        let saved = EpisodeSnapshot(
            episodes: (1...20).map(Episode.make), nextPage: 2, totalCount: 45, refreshedAt: fixedDate
        )
        let store = try await SwiftDataStore.makeTemporary(containing: saved)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        let snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes.map(\.id) == Array(1...40))
        #expect(snapshot.refreshedAt == fixedDate)
        #expect(await api.requestedPages == [2])
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("An empty page ends the list, even if the server says there is another one")
    func emptyPageEndsTheList() async throws {
        let api = StubAPI(pages: [
            1: .success(.make(ids: 1...2, hasNextPage: true, totalCount: 5)),
            2: .success(EpisodePage(episodes: [], hasNextPage: true, totalCount: 5)),
        ])
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })

        _ = try await repository.loadNextPage()
        let snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes.map(\.id) == [1, 2])
        #expect(snapshot.nextPage == nil)
    }

    @Test("The saved list is read once, then it comes from memory")
    func savedListReadOnce() async throws {
        #expect(await DefaultEpisodeRepository(api: StubAPI(), store: .makeTemporary()).loadCurrentSnapshot() == nil)

        let api = makeThreePageAPI()
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        let saved = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let store = try await SwiftDataStore.makeTemporary(containing: saved)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        #expect(await repository.loadCurrentSnapshot()?.totalCount == 45)

        // Answered from memory: a file changed behind the repository's back isn't read again.
        try await store.save(EpisodeSnapshot(
            episodes: [], totalCount: 99, refreshedAt: fixedDate.addingTimeInterval(30)
        ))
        #expect(await repository.loadCurrentSnapshot() == saved)

        _ = try await repository.refreshList()
        #expect(await repository.loadCurrentSnapshot()?.totalCount == 46)
    }

    @Test("A page that arrives after a refresh doesn't overwrite the refreshed list", .timeLimit(.minutes(1)))
    func latePageAfterRefresh() async throws {
        let api = makeThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })
        _ = try await repository.loadNextPage()

        let gate = Gate()
        await api.holdPage(2, until: gate)
        let lateLoad = Task { try await repository.loadNextPage() }
        while !(await api.requestedPages.contains(2)) { await Task.yield() }
        let refreshed = try await repository.refreshList()
        await gate.open()

        #expect(try await lateLoad.value == refreshed)
        #expect(try await store.loadEpisodes() == refreshed)
    }

    @Test("Two windows loading the same page at once add it only once", .timeLimit(.minutes(1)))
    func simultaneousPageLoadsAppendOnce() async throws {
        let api = makeThreePageAPI()
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })
        _ = try await repository.loadNextPage()

        let gate = Gate()
        await api.holdPage(2, until: gate)
        let first = Task { try await repository.loadNextPage() }
        let second = Task { try await repository.loadNextPage() }
        while await api.requestedPages.count < 3 { await Task.yield() }
        await gate.open()

        #expect(try await first.value.episodes.map(\.id) == Array(1...40))
        #expect(try await second.value == first.value)
        #expect(await api.requestedPages == [1, 2, 2])
        #expect(try await store.loadEpisodes() == first.value)
    }

    @Test("A failed refresh leaves the previous cache untouched")
    func failedRefreshKeepsCache() async throws {
        let api = makeThreePageAPI()
        await api.setPage(1, .failure(APIError.http(statusCode: 500)))
        let previous = EpisodeSnapshot(episodes: [.make(id: 1)], refreshedAt: fixedDate)
        let store = try await SwiftDataStore.makeTemporary(containing: previous)
        let repository = DefaultEpisodeRepository(api: api, store: store)

        await #expect(throws: RepositoryError.serverUnavailable) {
            try await repository.refreshList()
        }
        #expect(try await store.loadEpisodes() == previous)
    }

    @Test("A refresh cancelled before the response arrives saves nothing", .timeLimit(.minutes(1)))
    func cancelledRefreshSavesNothing() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store)

        let refresh = Task { try await repository.refreshList() }
        while await api.requestedPages.isEmpty { await Task.yield() }
        refresh.cancel()
        await gate.open()

        await #expect(throws: CancellationError.self) { try await refresh.value }
        #expect(try await store.loadEpisodes() == nil)
    }

    @Test("A new refresh can start before the cancelled request finishes", .timeLimit(.minutes(1)))
    func replacesCancelledRefresh() async throws {
        let api = makeThreePageAPI()
        let oldGate = Gate()
        let newGate = Gate()
        await api.holdPage(1, until: oldGate)
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store)

        let old = Task { try await repository.refreshList() }
        while await api.requestedPages.isEmpty { await Task.yield() }
        old.cancel()

        await api.holdPage(1, until: newGate)
        let replacement = Task { try await repository.refreshList() }
        while await api.requestedPages.count < 2 { await Task.yield() }

        await oldGate.open()
        await #expect(throws: CancellationError.self) { try await old.value }

        await newGate.open()
        let snapshot = try await replacement.value
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("Overlapping refreshes make one request and return the same snapshot", .timeLimit(.minutes(1)))
    func overlappingRefreshesShareOneRequest() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })

        let first = Task { try await repository.refreshList() }
        let second = Task { try await repository.refreshList() }
        while await repository.refreshCalls < 2 { await Task.yield() }
        await gate.open()

        #expect(try await first.value == second.value)
        #expect(await api.requestedPages == [1])
        _ = try await repository.refreshList()
        #expect(await api.requestedPages == [1, 1])
    }

    @Test("Cancelling one caller cancels the shared refresh, and nothing is saved", .timeLimit(.minutes(1)))
    func oneCancelledCallerCancelsSharedRefresh() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })

        let leaving = Task { try await repository.refreshList() }
        let staying = Task { try await repository.refreshList() }
        while await repository.refreshCalls < 2 { await Task.yield() }
        leaving.cancel()
        await gate.open()

        await #expect(throws: CancellationError.self) { try await staying.value }
        #expect(try await store.loadEpisodes() == nil)
    }

    @Test("A refresh cancelled after the response arrived still saves page 1")
    func refreshCancelledAfterResponseStillSaves() async throws {
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: CancelsAfterResponseAPI(), store: store, now: { fixedDate })

        // Its own task, so the cancellation doesn't reach the test itself.
        let snapshot = try await Task { try await repository.refreshList() }.value

        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(try await store.loadEpisodes() == snapshot)
    }
}

/// Returns page 1 but cancels the calling task on the way out, like a cancellation that
/// arrives just after the response.
private struct CancelsAfterResponseAPI: RickAndMortyAPI {
    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        withUnsafeCurrentTask { $0?.cancel() }
        return .make(ids: 1...20, hasNextPage: true)
    }

    func character(id: Int) async throws -> CharacterDetails {
        throw APIError.http(statusCode: 404)
    }

    func characters(ids: [Int]) async throws -> [CharacterDetails] {
        throw APIError.http(statusCode: 404)
    }

    func portrait(from url: URL) async throws -> Data {
        throw APIError.http(statusCode: 404)
    }
}
