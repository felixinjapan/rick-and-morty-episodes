import Foundation
import SwiftData

/// The saved list's own values; there is at most one.
/// Its episodes and pages are the `CachedEpisode` and `CachedPage` rows.
/// No relationships: with a single list they would only slow down saving.
@Model
final class CachedEpisodeSnapshot {
    var nextPage: Int?
    var totalCount: Int
    var refreshedAt: Date

    init(_ snapshot: EpisodeSnapshot) {
        nextPage = snapshot.nextPage
        totalCount = snapshot.totalCount
        refreshedAt = snapshot.refreshedAt
    }

    func update(_ snapshot: EpisodeSnapshot) {
        nextPage = snapshot.nextPage
        totalCount = snapshot.totalCount
        refreshedAt = snapshot.refreshedAt
    }
}

/// A row of an ordered list: the database keeps no order of its own, so `position` does.
protocol PositionedRecord: PersistentModel {
    associatedtype Value: Equatable

    var position: Int { get }
    var value: Value { get }

    init(
        _ value: Value,
        position: Int
    )
    func update(_ value: Value)
}

@Model
final class CachedEpisode: PositionedRecord {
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

@Model
final class CachedPage: PositionedRecord {
    var position: Int
    var episodeCount: Int
    var revision: String?

    init(
        _ page: EpisodeSnapshot.LoadedPage,
        position: Int
    ) {
        self.position = position
        episodeCount = page.episodeCount
        revision = page.revision
    }

    var value: EpisodeSnapshot.LoadedPage {
        .init(episodeCount: episodeCount, revision: revision)
    }

    func update(_ page: EpisodeSnapshot.LoadedPage) {
        episodeCount = page.episodeCount
        revision = page.revision
    }
}
