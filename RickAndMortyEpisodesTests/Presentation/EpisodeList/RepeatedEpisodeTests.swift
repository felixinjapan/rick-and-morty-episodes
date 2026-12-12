import Foundation
import Testing
@testable import RickAndMortyEpisodes

@MainActor
@Suite("Repeated episodes while paging", TemporaryTestDirectory())
struct RepeatedEpisodeTests {
    private func makeViewModel(api: StubAPI) -> EpisodeListViewModel {
        let repository = DefaultEpisodeRepository(api: api, store: .makeTemporary(), now: { fixedDate })
        return EpisodeListViewModel(
            repository: repository, refreshPolicy: .init(staleInterval: 3600), now: { fixedDate }
        )
    }

    @Test("When a page repeats an episode, the list starts over and loads that page again by itself")
    func repeatedEpisodeStartsOver() async {
        let api = makeThreePageAPI()
        let viewModel = makeViewModel(api: api)
        await viewModel.start()
        await viewModel.loadNextPage()
        await api.setPage(1, .success(.make(ids: 0...19, hasNextPage: true, totalCount: 46)))
        await api.setPage(2, .success(.make(ids: 20...39, hasNextPage: true, totalCount: 46)))

        await viewModel.loadNextPage()

        #expect(viewModel.episodes.map(\.id) == Array(0...39))
        #expect(viewModel.footer == .loading(page: 3))
        #expect(await api.requestedPages == [1, 2, 1, 2])
    }

    @Test("When the server always repeats an episode, the footer offers Retry")
    func alwaysRepeatedEpisodeShowsRetry() async {
        let api = makeThreePageAPI()
        await api.setPage(2, .success(.make(ids: 20...39, hasNextPage: true)))
        let viewModel = makeViewModel(api: api)
        await viewModel.start()
        await viewModel.loadNextPage()

        await viewModel.loadNextPage()

        #expect(viewModel.episodes.map(\.id) == Array(1...20))
        #expect(viewModel.footer == .failed(message: RepositoryError.unreadableData.userMessage))
    }
}
