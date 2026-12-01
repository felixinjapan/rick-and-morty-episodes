import Foundation

/// Bump `currentVersion` when changing the on-disk schema in a way older files can't be read with.
/// Optional fields added later, like `pages`, don't need a bump.
struct CachedEpisodeSnapshot: Codable {
    static let currentVersion = 2

    struct CachedEpisode: Codable {
        let id: Int
        let name: String
        let airDate: Date?
        let code: String
        let characterIDs: [Int]
    }

    struct CachedPage: Codable {
        let episodeCount: Int
        let revision: String?
    }

    let version: Int
    let episodes: [CachedEpisode]
    let nextPage: Int?
    let totalCount: Int
    let refreshedAt: Date
    /// Missing in files saved before page revisions were kept.
    let pages: [CachedPage]?
}

extension CachedEpisodeSnapshot {
    init(_ snapshot: EpisodeSnapshot) {
        version = Self.currentVersion
        episodes = snapshot.episodes.map {
            CachedEpisode(id: $0.id, name: $0.name, airDate: $0.airDate, code: $0.code, characterIDs: $0.characterIDs)
        }
        nextPage = snapshot.nextPage
        totalCount = snapshot.totalCount
        refreshedAt = snapshot.refreshedAt
        pages = snapshot.pages.map { CachedPage(episodeCount: $0.episodeCount, revision: $0.revision) }
    }

    func toDomain() -> EpisodeSnapshot {
        EpisodeSnapshot(
            episodes: episodes.map {
                Episode(id: $0.id, name: $0.name, airDate: $0.airDate, code: $0.code, characterIDs: $0.characterIDs)
            },
            nextPage: nextPage,
            totalCount: totalCount,
            refreshedAt: refreshedAt,
            pages: (pages ?? []).map { .init(episodeCount: $0.episodeCount, revision: $0.revision) }
        )
    }
}
