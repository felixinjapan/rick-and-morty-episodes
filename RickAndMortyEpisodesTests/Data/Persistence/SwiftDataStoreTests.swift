import Foundation
import SwiftData
import Testing
@testable import RickAndMortyEpisodes

@Suite("SwiftData store", TemporaryTestDirectory())
struct SwiftDataStoreTests {
    private let rick = StoredCharacter(details: .rick, savedAt: fixedDate)
    private let morty = StoredCharacter(
        details: CharacterDetails(
            id: 2,
            name: "Morty Smith",
            status: .alive,
            species: "Human",
            originName: "unknown",
            episodeCount: 51,
            imageURL: nil
        ),
        savedAt: fixedDate
    )
    private let snapshot = EpisodeSnapshot(
        episodes: (1...25).map(Episode.make),
        nextPage: 3,
        totalCount: 45,
        refreshedAt: fixedDate,
        pages: [.init(episodeCount: 20, revision: #"W/"6def-abc""#), .init(episodeCount: 5, revision: nil)]
    )

    /// A second connection to a saved database, to look at its rows.
    private func makeContext(_ directory: URL) throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: CachedEpisodeSnapshot.self,
            CachedEpisode.self,
            CachedPage.self,
            CachedCharacter.self,
            configurations: ModelConfiguration(url: directory.appending(path: SwiftDataStore.fileName))
        ))
    }

    @Test("Nothing saved reads as missing")
    func empty() async throws {
        let store = SwiftDataStore.makeTemporary()

        #expect(try await store.loadEpisodes() == nil)
        #expect(try await store.loadCharacters(ids: [1]).isEmpty)
    }

    @Test("The list keeps its order, page revisions and dates after the database is reopened")
    func episodesRoundTrip() async throws {
        let directory = SwiftDataStore.makeTemporaryDirectory()
        try await SwiftDataStore(directory: directory).save(snapshot)

        #expect(try await SwiftDataStore(directory: directory).loadEpisodes() == snapshot)
    }

    @Test("Saving a shorter, reordered list replaces the old one and removes the extra rows")
    func replacingList() async throws {
        let directory = SwiftDataStore.makeTemporaryDirectory()
        let store = SwiftDataStore(directory: directory)
        let shorter = EpisodeSnapshot(
            episodes: [.make(id: 2), .make(id: 1)],
            refreshedAt: fixedDate,
            pages: [.init(episodeCount: 2, revision: nil)]
        )
        try await store.save(snapshot)

        try await store.save(shorter)

        #expect(try await store.loadEpisodes() == shorter)
        let context = try makeContext(directory)
        #expect(try context.fetchCount(FetchDescriptor<CachedEpisodeSnapshot>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<CachedEpisode>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<CachedPage>()) == 1)
    }

    @Test("Appending a page keeps the rows already saved")
    func appendingPage() async throws {
        let directory = SwiftDataStore.makeTemporaryDirectory()
        let store = SwiftDataStore(directory: directory)
        let first = EpisodeSnapshot(
            episodes: (1...20).map(Episode.make),
            nextPage: 2,
            totalCount: 45,
            refreshedAt: fixedDate,
            pages: [.init(episodeCount: 20, revision: #"W/"6def-abc""#)]
        )
        try await store.save(first)
        // One connection for both reads: identifiers only compare within a container.
        let context = try makeContext(directory)
        let before = Set(try context.fetchIdentifiers(FetchDescriptor<CachedEpisode>()))

        try await store.save(snapshot)

        let after = Set(try context.fetchIdentifiers(FetchDescriptor<CachedEpisode>()))
        #expect(before.count == 20)
        #expect(after.count == 25)
        #expect(after.isSuperset(of: before))
        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("Every status and image URL survives saving", arguments: [CharacterStatus.alive, .dead, .unknown])
    func characterRoundTrip(status: CharacterStatus) async throws {
        let store = SwiftDataStore.makeTemporary()
        let stored = StoredCharacter(
            details: CharacterDetails(
                id: 7,
                name: "X",
                status: status,
                species: "Alien",
                originName: "Y",
                episodeCount: 2,
                imageURL: URL(string: "https://example.com/7.jpeg")
            ),
            savedAt: fixedDate
        )

        try await store.save(stored)

        #expect(try await store.loadCharacter(id: 7) == stored)
    }

    @Test("A batch reads back only the requested characters that were saved")
    func batch() async throws {
        let store = SwiftDataStore.makeTemporary()

        try await store.save([rick, morty])

        #expect(try await store.loadCharacters(ids: [1, 3, 1]) == [1: rick])
        #expect(try await store.loadCharacters(ids: [1, 2]) == [1: rick, 2: morty])
    }

    @Test("Saving a saved ID again updates it and leaves the others alone")
    func update() async throws {
        let directory = SwiftDataStore.makeTemporaryDirectory()
        let store = SwiftDataStore(directory: directory)
        let newer = StoredCharacter(
            details: CharacterDetails(
                id: 1,
                name: "Rick",
                status: .dead,
                species: "Robot",
                originName: "Citadel",
                episodeCount: 52,
                imageURL: nil
            ),
            savedAt: fixedDate.addingTimeInterval(60)
        )
        try await store.save([rick, morty])

        try await store.save([rick, newer])

        let reopened = SwiftDataStore(directory: directory)
        #expect(try await reopened.loadCharacters(ids: [1, 2]) == [1: newer, 2: morty])
        let context = try makeContext(directory)
        #expect(try context.fetchCount(FetchDescriptor<CachedCharacter>()) == 2)
    }

    @Test("A damaged database is replaced, so saving works again")
    func damagedDatabase() async throws {
        let store = try SwiftDataStore.makeDamaged()

        #expect(try await store.loadEpisodes() == nil)
        try await store.save(snapshot)

        #expect(try await store.loadEpisodes() == snapshot)
    }

    @Test("A database that can't be read is an error and is kept")
    func unreadableDatabase() async throws {
        let original = SwiftDataStore.makeTemporaryDirectory()
        try await SwiftDataStore(directory: original).save(snapshot)
        // A copy, which no connection has open yet.
        let directory = TemporaryTestDirectory.current.appending(path: UUID().uuidString)
        try FileManager.default.copyItem(at: original, to: directory)
        let path = directory.appending(path: SwiftDataStore.fileName).path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)

        await #expect(throws: (any Error).self) { try await SwiftDataStore(directory: directory).loadEpisodes() }

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        #expect(try await SwiftDataStore(directory: directory).loadEpisodes() == snapshot)
    }

    @Test("A store that can't create its folder throws")
    func unwritable() async throws {
        let store = try SwiftDataStore.makeUnwritable()

        await #expect(throws: (any Error).self) { try await store.save(snapshot) }
        await #expect(throws: (any Error).self) { try await store.save([rick]) }
    }

    @Test("The database folder is excluded from backup, even in folders whose names contain spaces")
    func backupExclusion() async throws {
        let directory = TemporaryTestDirectory.current
            .appending(path: "Application Support \(UUID().uuidString)/database")
        let store = SwiftDataStore(directory: directory)

        try await store.save(snapshot)

        #expect(try await store.loadEpisodes() == snapshot)
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
