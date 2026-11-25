import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("Episode repository", TemporaryTestDirectory())
struct EpisodeRepositoryTests {
    @Test("Refresh makes one request and saves a fresh page 1 with the cached pages after it")
    func refreshKeepsCachedPagesWhenCatalogueIsUnchanged() async throws {
        let api = makeThreePageAPI()
        let freshFirstPage = (1...20).map {
            Episode(id: $0, name: "Renamed \($0)", airDate: nil, code: "S01E\($0)", characterIDs: [1])
        }
        await api.setPage(1, .success(EpisodePage(episodes: freshFirstPage, hasNextPage: true, totalCount: 45)))
        let previous = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let store = try await FileEpisodeStore.makeTemporary(containing: previous)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        let snapshot = try await repository.refreshFirstPage()

        #expect(await api.requestedPages == [1])
        #expect(snapshot.episodes == freshFirstPage + previous.episodes.dropFirst(20))
        #expect(snapshot.nextPage == nil)
        #expect(snapshot.refreshedAt == fixedDate.addingTimeInterval(60))
        #expect(try await store.load() == snapshot)
    }

    @Test("A bigger catalogue keeps the whole cached pages and loads the rest on scroll")
    func refreshWhenCatalogueGrew() async throws {
        let api = makeThreePageAPI()
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        let previous = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let store = try await FileEpisodeStore.makeTemporary(containing: previous)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        let snapshot = try await repository.refreshFirstPage()

        // The last cached page had 5 of 20 places filled, so the new episode lands on it: load it again.
        #expect(snapshot.episodes.map(\.id) == Array(1...40))
        #expect(snapshot.nextPage == 3)
        #expect(snapshot.totalCount == 46)
    }

    @Test("A page 1 with other episodes keeps only the new page 1, even when the total is the same")
    func refreshWhenFirstPageShifted() async throws {
        // Episode 5 was removed and episode 46 added, so every page starts one episode later.
        let shiftedFirstPage = (1...21).filter { $0 != 5 }.map(Episode.make)
        let api = StubAPI(pages: [
            1: .success(EpisodePage(episodes: shiftedFirstPage, hasNextPage: true, totalCount: 45)),
        ])
        let previous = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let repository = DefaultEpisodeRepository(
            api: api, store: try await FileEpisodeStore.makeTemporary(containing: previous)
        )

        let snapshot = try await repository.refreshFirstPage()

        #expect(snapshot.episodes == shiftedFirstPage)
        #expect(snapshot.nextPage == 2)
        #expect(snapshot.totalCount == 45)
    }

    @Test("A smaller catalogue keeps only the new page 1")
    func refreshWhenCatalogueShrank() async throws {
        let api = makeThreePageAPI()
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 44)))
        let previous = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let repository = DefaultEpisodeRepository(
            api: api, store: try await FileEpisodeStore.makeTemporary(containing: previous)
        )

        let snapshot = try await repository.refreshFirstPage()

        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(snapshot.nextPage == 2)
    }

    @Test("A smaller catalogue while paging starts again from page 1 instead of skipping an episode")
    func pagingWhenCatalogueShrank() async throws {
        let api = makeThreePageAPI()
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })
        var snapshot = try await repository.loadNextPage()
        snapshot = try await repository.loadNextPage()

        // Episode 25 was removed, so episode 41 moved onto page 2, which is already loaded.
        let remaining = (1...45).filter { $0 != 25 }.map(Episode.make)
        for (page, start) in [(1, 0), (2, 20), (3, 40)] {
            let end = min(start + 20, remaining.count)
            await api.setPage(page, .success(EpisodePage(
                episodes: Array(remaining[start..<end]), hasNextPage: end < remaining.count, totalCount: 44
            )))
        }

        snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes == Array(remaining.prefix(20)))
        #expect(snapshot.nextPage == 2)
        #expect(snapshot.totalCount == 44)

        snapshot = try await repository.loadNextPage()
        snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes == remaining)
        #expect(snapshot.nextPage == nil)
        #expect(await api.requestedPages == [1, 2, 3, 1, 2, 3])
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

    @Test("Paging continues from the saved list, so a new launch doesn't start again from page 1")
    func pagingContinuesFromSavedList() async throws {
        let api = makeThreePageAPI()
        let saved = EpisodeSnapshot(
            episodes: (1...20).map(Episode.make), nextPage: 2, totalCount: 45, refreshedAt: fixedDate
        )
        let store = try await FileEpisodeStore.makeTemporary(containing: saved)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        let snapshot = try await repository.loadNextPage()

        #expect(snapshot.episodes.map(\.id) == Array(1...40))
        #expect(snapshot.refreshedAt == fixedDate)
        #expect(await api.requestedPages == [2])
        #expect(try await store.load() == snapshot)
    }

    @Test("The saved list is read once, then the list and episode count come from memory")
    func knownEpisodeCount() async throws {
        #expect(await DefaultEpisodeRepository(api: StubAPI(), store: .makeTemporary()).knownEpisodeCount() == nil)

        let api = makeThreePageAPI()
        await api.setPage(1, .success(.make(ids: 1...20, hasNextPage: true, totalCount: 46)))
        let saved = EpisodeSnapshot(episodes: (1...45).map(Episode.make), totalCount: 45, refreshedAt: fixedDate)
        let store = try await FileEpisodeStore.makeTemporary(containing: saved)
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate.addingTimeInterval(60) })

        #expect(await repository.knownEpisodeCount() == 45)

        // Answered from memory: a file changed behind the repository's back isn't read again.
        try await store.save(EpisodeSnapshot(
            episodes: [], totalCount: 99, refreshedAt: fixedDate.addingTimeInterval(30)
        ))
        #expect(await repository.knownEpisodeCount() == 45)
        #expect(await repository.loadCurrentSnapshot() == saved)

        _ = try await repository.refreshFirstPage()
        #expect(await repository.knownEpisodeCount() == 46)
    }

    @Test("A page that arrives after a refresh doesn't overwrite the refreshed list", .timeLimit(.minutes(1)))
    func latePageAfterRefresh() async throws {
        let api = makeThreePageAPI()
        let store = FileEpisodeStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })
        _ = try await repository.loadNextPage()

        let gate = Gate()
        await api.holdPage(2, until: gate)
        let lateLoad = Task { try await repository.loadNextPage() }
        while !(await api.requestedPages.contains(2)) { await Task.yield() }
        await api.setPage(1, .success(.make(ids: 101...120, hasNextPage: true)))
        let refreshed = try await repository.refreshFirstPage()
        await gate.open()

        #expect(try await lateLoad.value == refreshed)
        #expect(try await store.load() == refreshed)
    }

    @Test("A failed refresh leaves the previous cache untouched")
    func failedRefreshKeepsCache() async throws {
        let api = makeThreePageAPI()
        await api.setPage(1, .failure(APIError.http(statusCode: 500)))
        let previous = EpisodeSnapshot(episodes: [.make(id: 1)], refreshedAt: fixedDate)
        let store = try await FileEpisodeStore.makeTemporary(containing: previous)
        let repository = DefaultEpisodeRepository(api: api, store: store)

        await #expect(throws: RepositoryError.serverUnavailable) {
            try await repository.refreshFirstPage()
        }
        #expect(try await store.load() == previous)
    }

    @Test("A refresh cancelled before the response arrives saves nothing", .timeLimit(.minutes(1)))
    func cancelledRefreshSavesNothing() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let store = FileEpisodeStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store)

        let refresh = Task { try await repository.refreshFirstPage() }
        while await api.requestedPages.isEmpty { await Task.yield() }
        refresh.cancel()
        while await repository.refreshCallers != 0 { await Task.yield() }
        await gate.open()

        await #expect(throws: CancellationError.self) { try await refresh.value }
        #expect(try await store.load() == nil)
    }

    @Test("A new refresh can start before the cancelled request finishes", .timeLimit(.minutes(1)))
    func replacesCancelledRefresh() async throws {
        let api = makeThreePageAPI()
        let oldGate = Gate()
        let newGate = Gate()
        await api.holdPage(1, until: oldGate)
        let store = FileEpisodeStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store)

        let old = Task { try await repository.refreshFirstPage() }
        while await api.requestedPages.isEmpty { await Task.yield() }
        old.cancel()
        while await repository.refreshCallers != 0 { await Task.yield() }

        await api.holdPage(1, until: newGate)
        let replacement = Task { try await repository.refreshFirstPage() }
        while await api.requestedPages.count < 2 { await Task.yield() }

        await oldGate.open()
        await #expect(throws: CancellationError.self) { try await old.value }
        #expect(await repository.refreshCallers == 1)

        await newGate.open()
        let snapshot = try await replacement.value
        #expect(try await store.load() == snapshot)
        #expect(await repository.refreshCallers == 0)
    }

    @Test("Overlapping refreshes make one request and return the same snapshot", .timeLimit(.minutes(1)))
    func overlappingRefreshesShareOneRequest() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })

        let first = Task { try await repository.refreshFirstPage() }
        let second = Task { try await repository.refreshFirstPage() }
        while await repository.refreshCallers < 2 { await Task.yield() }
        await gate.open()

        #expect(try await first.value == second.value)
        #expect(await api.requestedPages == [1])
        _ = try await repository.refreshFirstPage()
        #expect(await api.requestedPages == [1, 1])
    }

    @Test("One caller cancelling doesn't cancel the refresh the others wait for", .timeLimit(.minutes(1)))
    func oneCancelledCallerKeepsSharedRefresh() async throws {
        let api = makeThreePageAPI()
        let gate = Gate()
        await api.holdPage(1, until: gate)
        let store = FileEpisodeStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: api, store: store, now: { fixedDate })

        let leaving = Task { try await repository.refreshFirstPage() }
        let staying = Task { try await repository.refreshFirstPage() }
        while await repository.refreshCallers < 2 { await Task.yield() }
        leaving.cancel()
        while await repository.refreshCallers > 1 { await Task.yield() }
        await gate.open()

        let snapshot = try await staying.value
        _ = try await leaving.value
        #expect(snapshot.episodes.count == 20)
        #expect(try await store.load() == snapshot)
    }

    @Test("A refresh cancelled after the response arrived still saves page 1")
    func refreshCancelledAfterResponseStillSaves() async throws {
        let store = FileEpisodeStore.makeTemporary()
        let repository = DefaultEpisodeRepository(api: CancelsAfterResponseAPI(), store: store, now: { fixedDate })

        // Its own task, so the cancellation doesn't reach the test itself.
        let snapshot = try await Task { try await repository.refreshFirstPage() }.value

        #expect(snapshot.episodes.map(\.id) == Array(1...20))
        #expect(try await store.load() == snapshot)
    }

    @Test("An unreadable cache is treated as no cache")
    func corruptCache() async throws {
        let fileURL = TemporaryTestDirectory.current.appending(path: "\(UUID().uuidString).json")
        try Data("not json".utf8).write(to: fileURL)
        let repository = DefaultEpisodeRepository(api: StubAPI(), store: FileEpisodeStore(fileURL: fileURL))
        #expect(await repository.loadCurrentSnapshot() == nil)
    }
}

/// Returns page 1 but cancels the calling task on the way out, like a cancellation that
/// arrives just after the response.
private struct CancelsAfterResponseAPI: RickAndMortyAPI {
    func episodes(page: Int) async throws -> EpisodePage {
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
