import Foundation
import SwiftData

/// The saved list's own values; there is at most one.
/// Its episodes are the `CachedEpisode` rows.
/// No relationship: with a single list it would only slow down saving.
@Model
final class CachedEpisodeSnapshot {
    var nextPage: Int?
    var totalCount: Int
    var refreshedAt: Date
    var pages: [EpisodeSnapshot.LoadedPage]

    init(_ snapshot: EpisodeSnapshot) {
        nextPage = snapshot.nextPage
        totalCount = snapshot.totalCount
        refreshedAt = snapshot.refreshedAt
        pages = snapshot.pages
    }

    func update(_ snapshot: EpisodeSnapshot) {
        nextPage = snapshot.nextPage
        totalCount = snapshot.totalCount
        refreshedAt = snapshot.refreshedAt
        pages = snapshot.pages
    }
}

@Model
final class CachedEpisode {
    /// The database keeps no order of its own.
    var position: Int
    var episodeID: Int
    var name: String
    var airDate: Date?
    var code: String
    var characterIDs: [Int]

    init(
        _ episode: Episode,
        position: Int
    ) {
        self.position = position
        episodeID = episode.id
        name = episode.name
        airDate = episode.airDate
        code = episode.code
        characterIDs = episode.characterIDs
    }

    var value: Episode {
        Episode(id: episodeID, name: name, airDate: airDate, code: code, characterIDs: characterIDs)
    }

    func update(_ episode: Episode) {
        episodeID = episode.id
        name = episode.name
        airDate = episode.airDate
        code = episode.code
        characterIDs = episode.characterIDs
    }
}
