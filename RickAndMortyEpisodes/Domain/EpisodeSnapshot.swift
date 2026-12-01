import Foundation

struct EpisodeSnapshot: Sendable, Equatable {
    /// One page of the list as it was loaded, so a refresh can ask the server whether it changed.
    struct LoadedPage: Sendable, Equatable {
        let episodeCount: Int
        /// See `EpisodePage.revision`.
        let revision: String?
    }

    let episodes: [Episode]
    let nextPage: Int?
    /// How many episodes exist in all, as the API last reported. A refresh compares it with the new
    /// value to tell whether the catalogue grew.
    let totalCount: Int
    /// When the server last confirmed the list: page 1 was fetched, or every loaded page was
    /// confirmed unchanged.
    let refreshedAt: Date
    /// The loaded pages in order, covering `episodes`. Empty when that isn't known (a list saved by
    /// an earlier version of the app); such a list is refreshed from page 1.
    let pages: [LoadedPage]

    init(
        episodes: [Episode], nextPage: Int? = nil, totalCount: Int? = nil, refreshedAt: Date,
        pages: [LoadedPage] = []
    ) {
        self.episodes = episodes
        self.nextPage = nextPage
        self.totalCount = totalCount ?? episodes.count
        self.refreshedAt = refreshedAt
        self.pages = pages
    }
}
