import Foundation
import Testing
@testable import RickAndMortyEpisodes

@Suite("File episode store", TemporaryTestDirectory())
struct FileEpisodeStoreTests {
    private func makeStore() -> (FileEpisodeStore, URL) {
        let directory = TemporaryTestDirectory.current.appending(path: UUID().uuidString)
        return (FileEpisodeStore(fileURL: directory.appending(path: "cache.json")), directory)
    }

    @Test("A cache file from another format version is treated as no cache", arguments: [
        // The format before versioning: the air date was text.
        #"{"episodes":[{"id":1,"name":"Pilot","airDate":"December 2, 2013","code":"S01E01","characterIDs":[1]}],"refreshedAt":0}"#,
        // Version 1, before the catalogue size was saved.
        #"{"version":1,"episodes":[],"refreshedAt":0}"#,
        #"{"version":99,"episodes":[],"refreshedAt":0}"#,
    ])
    func otherFormatVersion(json: String) async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: directory.appending(path: "cache.json"))

        #expect(try await store.load() == nil)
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

    @Test("A version 2 file saved before page revisions were kept still loads, without page records")
    func fileWithoutPageRecords() async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":2,"episodes":[{"id":1,"name":"Pilot","code":"S01E01","characterIDs":[1]}],"nextPage":2,"totalCount":51,"refreshedAt":0}"#
        try Data(json.utf8).write(to: directory.appending(path: "cache.json"))

        let loaded = try #require(try await store.load())

        #expect(loaded.episodes.map(\.id) == [1])
        #expect(loaded.pages.isEmpty)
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
