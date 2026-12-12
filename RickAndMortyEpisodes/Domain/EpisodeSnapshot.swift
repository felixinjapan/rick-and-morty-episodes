import Foundation

struct EpisodeSnapshot: Sendable, Equatable {
    struct LoadedPage: Sendable, Equatable {
        let episodeCount: Int
        let revision: String?
    }

    let episodes: [Episode]
    let nextPage: Int?
    let totalCount: Int
    /// When the server last confirmed the list: page 1 was fetched, or every loaded page was
    /// confirmed unchanged.
    let refreshedAt: Date
    /// The loaded pages in order, covering `episodes`.
    let pages: [LoadedPage]

    init(
        episodes: [Episode],
        nextPage: Int? = nil,
        totalCount: Int? = nil,
        refreshedAt: Date,
        pages: [LoadedPage] = []
    ) {
        self.episodes = episodes
        self.nextPage = nextPage
        self.totalCount = totalCount ?? episodes.count
        self.refreshedAt = refreshedAt
        self.pages = pages
    }
}
