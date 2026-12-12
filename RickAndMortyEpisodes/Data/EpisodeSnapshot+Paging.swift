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

        var hasRepeatedEpisode: Bool {
            Set(episodes.map(\.id)).count != episodes.count
        }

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
            totalCount: firstPage.totalCount,
            refreshedAt: refreshedAt,
            pages: [LoadedPage(firstPage)]
        )
    }

    /// The saved pages that can be checked with a revision, from page 1 up to the first one without.
    /// Empty if the page records don't cover the saved list.
    var revalidatablePages: [LoadedPage] {
        guard pages.reduce(0, { $0 + $1.episodeCount }) == episodes.count else { return [] }
        return Array(pages.prefix { $0.revision != nil })
    }

    func repeatsEpisode(in response: EpisodePage) -> Bool {
        !Set(episodes.map(\.id)).isDisjoint(with: response.episodes.map(\.id))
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
            totalCount: response.totalCount,
            refreshedAt: refreshedAt,
            pages: pages + [LoadedPage(response)]
        )
    }

    /// The list rebuilt from the pages a refresh checked.
    /// `latest` is the list now; it may have gained pages on scroll while the refresh ran.
    func refreshed(
        with checked: CheckedPages,
        keepingPagesOf latest: EpisodeSnapshot?,
        at date: Date
    ) -> EpisodeSnapshot {
        var episodes = checked.episodes
        var pages = checked.pages
        let nextPage: Int?
        if pages.count < self.pages.count {
            // Pages saved without a revision weren't checked, so they load again on scroll.
            nextPage = pages.count + 1
        } else if let latest, canKeepPages(of: latest, after: episodes) {
            episodes += latest.episodes.dropFirst(episodes.count)
            pages += latest.pages.dropFirst(pages.count)
            nextPage = latest.nextPage
        } else if let response = checked.lastResponse {
            nextPage = Self.nextPage(after: pages.count, response: response, loadedCount: episodes.count)
        } else {
            nextPage = self.nextPage
        }
        return EpisodeSnapshot(
            episodes: episodes,
            nextPage: nextPage,
            totalCount: totalCount,
            refreshedAt: date,
            pages: pages
        )
    }

    /// Whether pages added to the list during a refresh still follow the refreshed episodes.
    /// If the refresh changed the order, they could repeat or skip an episode, so they load again.
    private func canKeepPages(
        of latest: EpisodeSnapshot,
        after refreshedEpisodes: [Episode]
    ) -> Bool {
        latest.totalCount == totalCount
            && latest.pages.count > pages.count
            && latest.episodes.starts(with: episodes, by: { $0.id == $1.id })
            && refreshedEpisodes.elementsEqual(episodes, by: { $0.id == $1.id })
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
