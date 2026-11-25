import Foundation
import Testing
@testable import RickAndMortyEpisodes

@MainActor
@Suite("App root", TemporaryTestDirectory())
struct AppRootTests {
    private func makeRoot(repository: any EpisodeRepository) -> AppRoot {
        AppRoot(
            repositories: .init(
                episodes: repository,
                characters: DefaultCharacterRepository.makeTemporary(api: StubAPI()),
                portraits: DefaultPortraitRepository.makeTemporary(api: StubAPI())
            ),
            exporter: CharacterExporter(directory: TemporaryTestDirectory.current.appending(path: UUID().uuidString)).export,
            freshnessInterval: 3600
        )
    }

    /// The background task and the screens share one repository, as in the app; the task refreshes
    /// with `refreshFirstPage()`.
    private func makeRepository(initial: EpisodeSnapshot) async throws -> (DefaultEpisodeRepository, StubAPI) {
        let store = try await FileEpisodeStore.makeTemporary(containing: initial)
        let api = StubAPI(pages: [1: .success(.make(ids: 2...2, hasNextPage: false, totalCount: 1))])
        let repository = DefaultEpisodeRepository(
            api: api, store: store, now: { initial.refreshedAt.addingTimeInterval(60) }
        )
        return (repository, api)
    }

    @Test("Returning to a window shows a background refresh in its existing view model")
    func foregroundUpdatesOwnedViewModel() async throws {
        let initial = EpisodeSnapshot(episodes: [.make(id: 1)], refreshedAt: .now)
        let (repository, api) = try await makeRepository(initial: initial)
        let root = makeRoot(repository: repository)
        let viewModel = root.makeEpisodeListViewModel()
        await viewModel.start()
        #expect(viewModel.episodes == initial.episodes)

        _ = try await repository.refreshFirstPage()
        await viewModel.refreshIfNeeded()

        #expect(viewModel.episodes.map(\.id) == [2])
        // Only the background task's request: returning to the app reads the repository.
        #expect(await api.requestedPages == [1])
    }

    @Test("Windows keep separate episode lists while sharing the repository")
    func windowsOwnTheirListState() async throws {
        let initial = EpisodeSnapshot(episodes: [.make(id: 1)], refreshedAt: .now)
        let (repository, _) = try await makeRepository(initial: initial)
        let root = makeRoot(repository: repository)
        let first = root.makeEpisodeListViewModel()
        let second = root.makeEpisodeListViewModel()
        await first.start()
        await second.start()

        _ = try await repository.refreshFirstPage()
        await first.refreshIfNeeded()

        #expect(first.episodes.map(\.id) == [2])
        #expect(second.episodes.map(\.id) == [1])
        await second.refreshIfNeeded()
        #expect(second.episodes.map(\.id) == [2])
    }
}
