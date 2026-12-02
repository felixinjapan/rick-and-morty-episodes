import Foundation

actor FileEpisodeStore {
    static let defaultFileName = "episodes-cache.json"

    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The saved list, or `nil` if there is none. Throws if the file exists but can't be read or decoded.
    func load() throws -> EpisodeSnapshot? {
        try CacheFiles.load(CachedEpisodeSnapshot.self, from: fileURL)?
            .toDomain()
    }

    func save(_ snapshot: EpisodeSnapshot) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(CachedEpisodeSnapshot(snapshot))
        try CacheFiles.write(data, to: fileURL)
        CacheFiles.excludeFromBackup(fileURL)
    }
}
