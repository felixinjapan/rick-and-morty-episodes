import Foundation

struct EpisodePage: Sendable, Equatable {
    let episodes: [Episode]
    let hasNextPage: Bool
    let totalCount: Int
    /// The server's version of this page (the HTTP `ETag` for the live API), or `nil` if it sent none.
    /// A refresh sends it back to ask whether the page changed.
    let revision: String?

    init(
        episodes: [Episode],
        hasNextPage: Bool,
        totalCount: Int,
        revision: String? = nil
    ) {
        self.episodes = episodes
        self.hasNextPage = hasNextPage
        self.totalCount = totalCount
        self.revision = revision
    }
}
