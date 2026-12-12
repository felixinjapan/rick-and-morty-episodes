import Foundation
import os
import Testing
@testable import RickAndMortyEpisodes

let apiToDomainErrors: [(APIError, RepositoryError)] = [
    (.offline, .offline),
    (.timedOut, .timedOut),
    (.http(statusCode: 404), .notFound),
    (.http(statusCode: 429), .serverUnavailable),
    (.http(statusCode: 503), .serverUnavailable),
    (.invalidResponse, .serverUnavailable),
    (.decoding, .unreadableData),
    (.http(statusCode: 400), .failed),
    (.transport(.cannotFindHost), .failed),
]

@Suite("Character repository", TemporaryTestDirectory())
struct CharacterRepositoryTests {
    @Test("Network errors reach callers as domain errors", arguments: apiToDomainErrors)
    func errorTranslation(
        apiError: APIError,
        expected: RepositoryError
    ) async {
        let repository = DefaultCharacterRepository.makeTemporary(api: StubAPI(characters: [1: .failure(apiError)]))
        await #expect(throws: expected) {
            try await repository.character(id: 1)
        }
    }

    @Test("A response with another character's details is refused and not saved")
    func wrongCharacterIsRefused() async throws {
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultCharacterRepository.makeTemporary(
            api: StubAPI(characters: [2: .success(.rick)]), store: store
        )

        await #expect(throws: RepositoryError.unreadableData) { try await repository.character(id: 2) }

        #expect(try await store.loadCharacters(ids: [1, 2]).isEmpty)
    }

    @Test("Opening a character always asks the server, so a changed status shows")
    func openingAsksTheServer() async throws {
        let api = StubAPI(characters: [1: .success(.rick)])
        let store = SwiftDataStore.makeTemporary()
        let repository = DefaultCharacterRepository.makeTemporary(api: api, store: store)
        #expect(try await repository.character(id: 1).status == .alive)

        await api.setCharacter(1, .success(.deadRick))

        #expect(try await repository.character(id: 1) == .deadRick)
        #expect(await api.requestedCharacters == [1, 1])
        #expect(try await store.loadCharacter(id: 1)?.details == .deadRick)
        #expect(await repository.characters(ids: [1]) == [1: .deadRick], "The list uses the updated details")
    }

    @Test("A character opened in an earlier session is read from disk when offline")
    func savedAcrossSessions() async throws {
        let store = SwiftDataStore.makeTemporary()
        let first = DefaultCharacterRepository.makeTemporary(
            api: StubAPI(characters: [1: .success(.rick)]), store: store
        )
        _ = try await first.character(id: 1)

        let offline = StubAPI(characters: [1: .failure(APIError.offline)])
        let second = DefaultCharacterRepository.makeTemporary(api: offline, store: store)

        #expect(try await second.character(id: 1) == .rick)
    }

    @Test("An episode requests only uncached IDs in one batch and saves the available details")
    func episodeBatch() async throws {
        let store = SwiftDataStore.makeTemporary()
        try await store.save(StoredCharacter(details: .rick, savedAt: fixedDate))
        let api = StubAPI(characters: [2: .success(.morty)])
        let repository = DefaultCharacterRepository.makeTemporary(api: api, store: store)

        #expect(await repository.characters(ids: [1, 2, 2, 99999]) == [1: .rick, 2: .morty])
        #expect(await api.requestedCharacterBatches == [[2, 99999]])
        #expect(await api.requestedCharacters.isEmpty)
        #expect(try await store.loadCharacter(id: 2)?.details == .morty)
        #expect(await repository.characters(ids: [1, 2]) == [1: .rick, 2: .morty])
        #expect(await api.requestedCharacterBatches == [[2, 99999]])
    }

    @Test("A rate-limited episode batch still returns out of date saved details")
    func rateLimitedEpisodeBatch() async throws {
        let store = SwiftDataStore.makeTemporary()
        try await store.save(StoredCharacter(details: .rick, savedAt: fixedDate))
        let api = StubAPI(characters: [1: .failure(APIError.http(statusCode: 429))])
        let repository = DefaultCharacterRepository.makeTemporary(
            api: api, store: store, now: { fixedDate.addingTimeInterval(7200) }
        )

        #expect(await repository.characters(ids: [1, 2]) == [1: .rick])
        #expect(await api.requestedCharacterBatches == [[1, 2]])
    }

    @Test("A batch the server answers with not found leaves out the out of date details")
    func notFoundBatchLeavesOutOldDetails() async throws {
        let repository = try await makeRepositoryWithStaleDetails(failingWith: APIError.http(statusCode: 404))

        #expect(await repository.characters(ids: [1]).isEmpty)
    }

    @Test("Out of date details missing from a successful batch are left out")
    func partialBatchLeavesOutOldDetails() async throws {
        let store = SwiftDataStore.makeTemporary()
        try await store.save(StoredCharacter(details: .rick, savedAt: fixedDate))
        let api = StubAPI(characters: [2: .success(.morty)])
        let repository = DefaultCharacterRepository.makeTemporary(
            api: api, store: store, now: { fixedDate.addingTimeInterval(7200) }
        )

        #expect(await repository.characters(ids: [1, 2]) == [2: .morty])
        #expect(await api.requestedCharacterBatches == [[1, 2]])
    }

    @Test("Characters a batch didn't ask for are neither returned nor saved")
    func unrequestedCharactersAreIgnored() async throws {
        let store = SwiftDataStore.makeTemporary()
        let api = StubAPI(characters: [1: .success(.rick), 3: .success(.morty)])
        let repository = DefaultCharacterRepository.makeTemporary(api: api, store: store)

        #expect(await repository.characters(ids: [1, 3]) == [1: .rick])
        #expect(try await Set(store.loadCharacters(ids: [1, 2, 3]).keys) == [1])
    }

    @Test("The list fetches saved details again once they reach the maximum age")
    func tooOld() async {
        let clock = OSAllocatedUnfairLock(initialState: fixedDate)
        let api = StubAPI(characters: [1: .success(.rick)])
        let repository = DefaultCharacterRepository.makeTemporary(
            api: api, maxAge: 3600, now: { clock.withLock { $0 } }
        )
        _ = await repository.characters(ids: [1])

        clock.withLock { $0 = fixedDate.addingTimeInterval(3599) }
        _ = await repository.characters(ids: [1])
        #expect(await api.requestedCharacterBatches == [[1]])

        clock.withLock { $0 = fixedDate.addingTimeInterval(3601) }
        _ = await repository.characters(ids: [1])
        #expect(await api.requestedCharacterBatches == [[1], [1]])
    }

    @Test(
        "Out of date details are still served when fetching them again fails",
        arguments: [APIError.offline, .timedOut, .http(statusCode: 503)]
    )
    func staleDetailsServedWhenFetchFails(apiError: APIError) async throws {
        let repository = try await makeRepositoryWithStaleDetails(failingWith: apiError)

        #expect(try await repository.character(id: 1) == .rick)
    }

    @Test("A character the server says no longer exists is not served from old details")
    func notFoundIsNotServedFromOldDetails() async throws {
        let repository = try await makeRepositoryWithStaleDetails(failingWith: APIError.http(statusCode: 404))

        await #expect(throws: RepositoryError.notFound) { try await repository.character(id: 1) }
    }

    @Test("A cancelled request is not answered with old details")
    func cancellationIsNotServedFromOldDetails() async throws {
        let repository = try await makeRepositoryWithStaleDetails(failingWith: CancellationError())

        await #expect(throws: CancellationError.self) { try await repository.character(id: 1) }
    }

    private func makeRepositoryWithStaleDetails(
        failingWith error: any Error
    ) async throws -> DefaultCharacterRepository {
        let clock = OSAllocatedUnfairLock(initialState: fixedDate)
        let api = StubAPI(characters: [1: .success(.rick)])
        let repository = DefaultCharacterRepository.makeTemporary(
            api: api, maxAge: 3600, now: { clock.withLock { $0 } }
        )
        _ = try await repository.character(id: 1)

        clock.withLock { $0 = fixedDate.addingTimeInterval(7200) }
        await api.setCharacter(1, .failure(error))
        return repository
    }

    @Test("A failed save doesn't fail the load")
    func saveFailureIsIgnored() async throws {
        let api = StubAPI(characters: [1: .success(.rick)])
        let repository = DefaultCharacterRepository.makeTemporary(api: api, store: try .makeUnwritable())

        #expect(try await repository.character(id: 1) == .rick)
        #expect(await repository.characters(ids: [1]) == [1: .rick])
        #expect(await api.requestedCharacterBatches.isEmpty)
    }
}
