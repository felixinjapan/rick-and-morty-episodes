import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("File episode store", TemporaryTestDirectory())
struct FileEpisodeStoreTests {
    private func makeStore() -> (FileEpisodeStore, URL) {
        let directory = TemporaryTestDirectory.current.appending(path: UUID().uuidString)
        return (FileEpisodeStore(fileURL: directory.appending(path: "cache.json")), directory)
    }

    @Test("A cache file in another layout fails to load, so the repository treats it as no cache", arguments: [
        // The air date as text.
        #"{"episodes":[{"id":1,"name":"Pilot","airDate":"December 2, 2013","code":"S01E01","characterIDs":[1]}],"refreshedAt":0}"#,
        // No page records or total.
        #"{"episodes":[],"refreshedAt":0}"#,
    ])
    func otherLayout(json: String) async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: directory.appending(path: "cache.json"))

        await #expect(throws: (any Error).self) { try await store.load() }
    }

    @Test("Page revisions are saved and read back")
    func pageRevisionsRoundTrip() async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshot = EpisodeSnapshot(
            episodes: (1...25).map(Episode.make), nextPage: 3, totalCount: 45, refreshedAt: fixedDate,
            pages: [.init(episodeCount: 20, revision: #"W/"6def-abc""#), .init(episodeCount: 5, revision: nil)]
        )

        try await store.save(snapshot)

        #expect(try await store.load() == snapshot)
    }

    @Test("Works in folders whose names contain spaces, like Application Support")
    func pathWithSpaces() async throws {
        let directory = TemporaryTestDirectory.current
            .appending(path: "Application Support \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileEpisodeStore(fileURL: directory.appending(path: "cache.json"))
        let snapshot = EpisodeSnapshot(episodes: [.make(id: 1)], refreshedAt: fixedDate)

        try await store.save(snapshot)

        #expect(try await store.load() == snapshot)
    }
}
