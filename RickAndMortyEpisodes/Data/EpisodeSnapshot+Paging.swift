import Foundation

/// How the list grows page by page, and how a refresh rebuilds it.
/// Plain values, so `DefaultEpisodeRepository` is left with the requests and their timing.
extension EpisodeSnapshot {
    /// The pages a refresh has checked so far, from page 1.
    struct CheckedPages {
        private(set) var episodes: [Episode] = []
        private(set) var pages: [LoadedPage] = []
        /// `nil` if the last checked page was unchanged.
        private(set) var lastResponse: EpisodePage?
        /// Whether the server said that the last checked page ends its list.
        var reachedEnd: Bool { lastResponse?.hasNextPage == false }

        mutating func addChanged(_ response: EpisodePage) {
            episodes += response.episodes
            pages.append(LoadedPage(response))
            lastResponse = response
        }

        mutating func addUnchanged(
            _ page: LoadedPage,
            from saved: EpisodeSnapshot
        ) {
            episodes += saved.episodes.dropFirst(episodes.count).prefix(page.episodeCount)
            pages.append(page)
            lastResponse = nil
        }
    }

    /// A new list that starts with page 1.
    init(
        firstPage: EpisodePage,
        refreshedAt: Date
    ) {
        self.init(
            episodes: firstPage.episodes,
            nextPage: Self.nextPage(after: 1, response: firstPage, loadedCount: firstPage.episodes.count),
            refreshedAt: refreshedAt,
            pages: [LoadedPage(firstPage)]
        )
    }

    /// The list with a downloaded page added at the end.
    func appending(
        _ response: EpisodePage,
        page: Int
    ) -> EpisodeSnapshot {
        let episodes = episodes + response.episodes
        return EpisodeSnapshot(
            episodes: episodes,
            nextPage: Self.nextPage(after: page, response: response, loadedCount: episodes.count),
            refreshedAt: refreshedAt,
            pages: pages + [LoadedPage(response)]
        )
    }

    /// The list rebuilt from the pages a refresh checked.
    /// `latest` is the list now; it may have gained pages on scroll while the refresh ran.
    /// They are kept, unless the server's list now ends before them.
    func refreshed(
        with checked: CheckedPages,
        keepingPagesOf latest: EpisodeSnapshot?,
        at date: Date
    ) -> EpisodeSnapshot {
        var episodes = checked.episodes
        var pages = checked.pages
        let nextPage: Int?
        if !checked.reachedEnd, let latest, latest.pages.count > pages.count {
            episodes += latest.episodes.dropFirst(episodes.count)
            pages += latest.pages.dropFirst(pages.count)
            nextPage = latest.nextPage
        } else if let response = checked.lastResponse {
            nextPage = Self.nextPage(after: pages.count, response: response, loadedCount: episodes.count)
        } else {
            nextPage = self.nextPage
        }
        return EpisodeSnapshot(episodes: episodes, nextPage: nextPage, refreshedAt: date, pages: pages)
    }

    /// The page to load next, or `nil` at the end of the list.
    /// `hasNextPage` alone isn't enough: an empty page, or a complete list, also ends it.
    private static func nextPage(
        after page: Int,
        response: EpisodePage,
        loadedCount: Int
    ) -> Int? {
        guard response.hasNextPage, !response.episodes.isEmpty, loadedCount < response.totalCount else { return nil }
        return page + 1
    }
}

private extension EpisodeSnapshot.LoadedPage {
    init(_ page: EpisodePage) {
        self.init(episodeCount: page.episodes.count, revision: page.revision)
    }
}
